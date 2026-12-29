--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;          use Ada.Strings.Unbounded;

with Adi.Build_Profile;
with Adi.Core;                       use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Calc.Testing;
with Adi.CSS_Parser;
with Adi.CSS_Styles;                 use Adi.CSS_Styles;
use Adi.CSS_Styles.Store_Statistics;
with Adi.CSS_Styles.Rule_Pools;      use Adi.CSS_Styles.Rule_Pools;
with Adi.CSS_Styles.Testing;
with Test_Support;                   use Test_Support;

--  Value arenas: a reference or id into one carries the local bit and
--  the arena's number, every reader answers it through the registry,
--  what names an arena's value goes to that arena, and a released
--  arena's values read as their type's none. Nothing here reaches the
--  global stores: their counts stay as they were.
procedure Value_Arena_Test is

   package VA renames Adi.CSS_Styles.Testing;
   use type VA.Arena;

   function Img (K : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

   type Value_Counts is array (Value_Store_Name) of Natural;

   type Global_Counts is record
      Values    : Value_Counts;
      Texts     : Natural;
      Gradients : Natural;
      Paints    : Natural;
      Dashes    : Natural;
      Calc      : Natural;
      Rule_Sets : Natural;
   end record;

   function Take return Global_Counts is
     ((Values    => [for S in Value_Store_Name => Entries (S)],
       Texts     => Interned_Texts,
       Gradients => Interned_Gradients,
       Paints    => Interned_Paints,
       Dashes    => Interned_Dash_Arrays,
       Calc      => Adi.CSS_Calc.Node_Count,
       Rule_Sets => Interned_Rule_Sets));

   Before : Global_Counts;

   --  Bit 31 stored, bit 30 local, the arena's number in bits 29..20,
   --  the index below.
   function Local_Ref_Bits (A : VA.Arena; Index : Natural) return Long_Long_Integer is
     (2 ** 31 + 2 ** 30 + Long_Long_Integer (A) * 2 ** 20
      + Long_Long_Integer (Index));

   ---------------------------------------------------------------------
   --  Every value store's reader, through an arena and after it.
   ---------------------------------------------------------------------

   --  Make builds the value inside the arena's scope, so any text or
   --  gradient it names is the arena's too.
   generic
      type T is private;
      with function Make return T;
      with function Intern (V : T) return Value_Ref is <>;
      with function Read (R : Value_Ref) return T;
      None : T;
   procedure Round_Trip (Name : String);

   procedure Round_Trip (Name : String) is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      V     : T;
      R     : Value_Ref;
   begin
      VA.Enter (A, Saved);
      V := Make;
      R := Intern (V);
      VA.Leave (Saved);
      Assert (VA.Arena_Of (R) = A, Name & ": the reference names the arena");
      Assert (Adi.CSS_Styles.Testing.Bits (R) = Local_Ref_Bits (A, 1),
              Name & ": stored, local, the arena's number, index 1 (got "
              & Img (Adi.CSS_Styles.Testing.Bits (R)) & ")");
      Assert (Read (R) = V, Name & ": reads back");
      Assert (VA.Value_Count (A) >= 1, Name & ": the arena counts it");
      VA.Release (A);
      Assert (A = VA.Global, Name & ": release leaves the name global");
      Assert (Read (R) = None, Name & ": a released arena's value reads as none");
   end Round_Trip;

   function Stops return Gradient_Stop_Array is
     ([1 => Gradient_Stop_Auto (C (Red)), 2 => Gradient_Stop_Auto (C (Blue)),
       others => <>]);

   function Make_Color return Color_Value is (RGBA (1, 2, 3, 0.5));
   function Make_Length return Length_Value is (Px (10.5));
   function Make_Size return Size_Value is ((Kind => Fixed, Size => Px (10.5)));
   function Make_Box return CSS_Box_Value is (CSS_Box (Px (1.5), Px (2.5)));
   function Make_B_Width return Border_Width_Value is (Border_Width (Px (1.5)));
   function Make_B_Color return Border_Color_Value is
     (Border_Color (RGBA (9, 8, 7, 0.5)));
   function Make_B_Style return Border_Style_Value is
     (Border_Style (Solid, Dashed, Solid, Dashed));
   function Make_B_Radius return Border_Radius_Value is (Radius (Px (3.5)));
   function Make_Gap return Gap_Value is (Gap (Px (4.5)));
   function Make_Shadow return Box_Shadow_Value is
     ((Offset_X => Px (2), Offset_Y => Px (3), others => <>));
   function Make_Trans return Transition_Spec is
     ((No_Transition with delta Duration => 0.25));
   function Make_Opacity return Opacity_Value is (0.5);
   function Make_Inset return Inset_Value is ((Kind => Fixed, Length => Px (3.5)));
   function Make_L_Height return Line_Height_Value is
     ((Kind => LH_Number, Multiplier => 1.5));
   function Make_Basis return Flex_Basis_Value is ((Kind => Fixed, Size => Px (7.5)));
   function Make_Position return Object_Position_Value is
     (Object_Position (Px (1.5), Pct (20.0)));
   function Make_Url return Background_Image_Value is
     (Background_Image_URL ("arena/a.png"));
   function Make_Gradient return Background_Image_Value is
     (Linear_Gradient (33.0, Stops, 2));
   function Make_Family return Font_Family_Value is
     ((Kind => By_Name, Name => Intern_Text ("Arena Sans")));
   function Make_L_Type return List_Style_Type_Value is (List_String ("->"));
   function Make_L_Image return List_Style_Image_Value is (List_Image ("arena/b.png"));
   function Make_Content return Content_Value is
     ((Kind => Content_Text, Text => Intern_Text ("arena text")));
   function Make_Mask return Mask_Size_Value is
     ((Kind => Mask_Lengths, Width => Px (5), others => <>));
   function Make_Order return Order_Value is (-3);
   function Make_Z return Z_Index_Value is (-5);
   function Make_Margin return Margin_Value is (Margin (Px (1.5)));
   function Make_Tracks return Grid_Track_List is
     (Track_List ([1 => Length_Track (Px (12.0))], Line_Names ("1 a/2 b")));
   function Intern_Tracks (V : Grid_Track_List) return Value_Ref is (Intern (Tracks_Id (V)));
   function Read_Tracks (R : Value_Ref) return Grid_Track_List is (Tracks_Of (Tracks_Id_Of (R)));
   function Make_Line return Grid_Line_Value is
     (Grid_Line (Number => 2, Name => "arena-line"));

   --  Decorations are held by an id.
   procedure Test_Decorations is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      V     : constant Decoration_Value :=
        (Line => Decoration_Underline, Color => C (Red), others => <>);
      Id    : Decorations_Id;
   begin
      VA.Enter (A, Saved);
      Id := Intern (V);
      VA.Leave (Saved);
      Assert (Decoration_Of (Id) = V and then VA.Value_Count (A) = 1,
              "decorations: read back from the arena");
      VA.Release (A);
      Assert (Decoration_Of (Id) = (others => <>),
              "decorations: a released arena's reads as none");
   end Test_Decorations;

   procedure Test_Readers is
      procedure Color is new Round_Trip
        (Color_Value, Make_Color, Read => Color_Of, None => C (Transparent));
      procedure Length is new Round_Trip
        (Length_Value, Make_Length, Read => Length_Of, None => Zero_Length);
      procedure Size is new Round_Trip
        (Size_Value, Make_Size, Read => Size_Of, None => Default_Size);
      procedure Box is new Round_Trip
        (CSS_Box_Value, Make_Box, Read => Box_Of, None => Default_CSS_Box);
      procedure B_Width is new Round_Trip
        (Border_Width_Value, Make_B_Width, Read => Border_Width_Of,
         None => Default_Border_Width);
      procedure B_Color is new Round_Trip
        (Border_Color_Value, Make_B_Color, Read => Border_Color_Of,
         None => Default_Border_Color_Val);
      procedure B_Style is new Round_Trip
        (Border_Style_Value, Make_B_Style, Read => Border_Style_Of,
         None => Default_Border_Style);
      procedure B_Radius is new Round_Trip
        (Border_Radius_Value, Make_B_Radius, Read => Border_Radius_Of,
         None => Default_Radius);
      procedure Gaps is new Round_Trip
        (Gap_Value, Make_Gap, Read => Gap_Of, None => Default_Gap);
      procedure Shadow is new Round_Trip
        (Box_Shadow_Value, Make_Shadow, Read => Box_Shadow_Of, None => No_Shadow);
      procedure Trans is new Round_Trip
        (Transition_Spec, Make_Trans, Read => Transition_Of, None => Default_Transition);
      procedure Opacity is new Round_Trip
        (Opacity_Value, Make_Opacity, Read => Opacity_Of, None => 0.0);
      procedure Inset is new Round_Trip
        (Inset_Value, Make_Inset, Read => Inset_Of, None => Default_Inset);
      procedure L_Height is new Round_Trip
        (Line_Height_Value, Make_L_Height, Read => Line_Height_Of,
         None => Default_Line_Height);
      procedure Basis is new Round_Trip
        (Flex_Basis_Value, Make_Basis, Read => Flex_Basis_Of, None => Default_Flex_Basis);
      procedure Position is new Round_Trip
        (Object_Position_Value, Make_Position, Read => Object_Position_Of,
         None => Default_Object_Position);
      procedure Url is new Round_Trip
        (Background_Image_Value, Make_Url, Read => Background_Image_Of,
         None => Default_Background_Image);
      procedure Gradient is new Round_Trip
        (Background_Image_Value, Make_Gradient, Read => Background_Image_Of,
         None => Default_Background_Image);
      procedure Family is new Round_Trip
        (Font_Family_Value, Make_Family, Read => Font_Family_Of,
         None => Default_Font_Family);
      procedure L_Type is new Round_Trip
        (List_Style_Type_Value, Make_L_Type, Read => List_Style_Type_Of,
         None => Default_List_Style_Type);
      procedure L_Image is new Round_Trip
        (List_Style_Image_Value, Make_L_Image, Read => List_Style_Image_Of,
         None => No_List_Image);
      procedure Cont is new Round_Trip
        (Content_Value, Make_Content, Read => Content_Of, None => Default_Content);
      procedure Mask is new Round_Trip
        (Mask_Size_Value, Make_Mask, Read => Mask_Size_Of, None => Default_Mask_Size);
      procedure Order is new Round_Trip
        (Order_Value, Make_Order, Read => Order_Of, None => Default_Order);
      procedure Z is new Round_Trip
        (Z_Index_Value, Make_Z, Read => Z_Index_Of, None => Default_Z_Index);
      procedure Marg is new Round_Trip
        (Margin_Value, Make_Margin, Read => Margin_Of, None => Zero_Margin);
      procedure Tracks is new Round_Trip
        (Grid_Track_List, Make_Tracks, Intern_Tracks, Read => Read_Tracks,
         None => Default_Grid_Track_List);
      procedure Line is new Round_Trip
        (Grid_Line_Value, Make_Line, Read => Grid_Line_Of, None => Auto_Grid_Line);
   begin
      Section ("every value store's reader answers a local reference");
      Color ("color");
      Length ("length");
      Size ("size");
      Box ("box");
      B_Width ("border width");
      B_Color ("border color");
      B_Style ("border style");
      B_Radius ("border radius");
      Gaps ("gap");
      Shadow ("box shadow");
      Trans ("transition");
      Opacity ("opacity");
      Inset ("inset");
      L_Height ("line height");
      Basis ("flex basis");
      Position ("object position");
      Url ("background image (url)");
      Gradient ("background image (gradient)");
      Family ("font family");
      L_Type ("list style type");
      L_Image ("list style image");
      Cont ("content");
      Mask ("mask size");
      Order ("order");
      Z ("z-index");
      Marg ("margin");
      Tracks ("track list");
      Line ("grid line");
      Test_Decorations;
   end Test_Readers;

   ---------------------------------------------------------------------
   --  The ids, and calc()
   ---------------------------------------------------------------------

   procedure Test_Ids is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      T     : CSS_Text_Id;
      P     : Paint_Id;
      D     : Dash_Array_Id;
      G     : Grid_Lines_Id;
      K     : Grid_Tracks_Id;
      L     : Length_Value;
      Set   : Grid_Line_Set := Unnamed_Lines;
      List  : Grid_Track_List;
      Calc_Before : constant Natural := Adi.CSS_Calc.Node_Count;

      function Leaf (Part : Length_Value) return Float is
        (if Part.Unit = Pct then Part.Amount * 2.0 else Part.Amount);
   begin
      Section ("ids carry the local bit and the arena's number");
      VA.Enter (A, Saved);
      T := Intern_Text ("arena-only text");
      Set (Row_Start_Line) := (Line_Named, Grid_Line (Name => "arena-area"));
      G := Grid_Lines (Set);
      List.Count := 2;
      K := Tracks_Id (List);
      VA.Leave (Saved);
      P := VA.Paint_URL ("#arena-paint", A);
      D := VA.Dashes ([Px (3), Px (1.5)], A);

      Assert (VA.Arena_Of (T) = A and then Text_Of (T) = "arena-only text", "text");
      Assert (Natural (T) = 2 ** 30 + Natural (A) * 2 ** 20 + 1,
              "a text id: the local bit, the number, index 1");
      Assert (VA.Arena_Of (P) = A
              and then Paint_Of (P).Kind = Paint_URL
              and then Text_Of (Paint_Of (P).Reference) = "#arena-paint", "paint");
      Assert (VA.Arena_Of (D) = A and then Dash_Count (D) = 2
              and then Dash_At (D, 2) = Px (1.5), "dash array");
      Assert (VA.Arena_Of (G) = A
              and then Text_Of (Lines_Of (G) (Row_Start_Line).Line.Name) = "arena-area",
              "grid line set");
      Assert (VA.Arena_Of (K) = A and then Tracks_Of (K).Count = 2, "track list id");

      Assert (VA.Parse_Calc ("calc(100% - 3px)", L, A), "calc() parses into the arena");
      Assert (VA.Arena_Of (L) = A, "a calc() length names the arena");
      Assert (L.Amount < 0.0, "its amount is negative (got" & L.Amount'Image & ")");
      Assert (Adi.CSS_Calc.Image (L) = "calc(100% - 3px)",
              "its expression prints (got " & Adi.CSS_Calc.Image (L) & ")");
      Assert (abs (Adi.CSS_Calc.Evaluate (L, Leaf'Access) - 197.0) < 0.001, "it evaluates");
      Assert (Adi.CSS_Calc.Has_Percent (L), "it holds a percentage");
      declare
         Again : Length_Value;
         Read  : constant Boolean :=
           VA.Parse_Calc ("calc(100% - 3px)", Again, A);
      begin
         Assert (Read and then Again = L, "the same expression is the same length");
      end;
      Assert (Adi.CSS_Calc.Node_Count = Calc_Before, "the global calc() table is untouched");

      Section ("a released arena's ids read as none");
      VA.Release (A);
      Assert (Text_Of (T) = "", "text");
      Assert (Paint_Of (P).Kind = Paint_None, "paint");
      Assert (Dash_Count (D) = 0, "dash array");
      Assert (Lines_Of (G) = Unnamed_Lines, "grid line set");
      Assert (Tracks_Of (K) = Default_Grid_Track_List, "track list id");
      Assert (Adi.CSS_Calc.Evaluate (L, Leaf'Access) = 0.0, "calc() evaluates to zero");
      Assert (Adi.CSS_Calc.Image (L) = "calc(0px)", "calc() prints as zero");
      Assert (not Adi.CSS_Calc.Has_Percent (L), "calc() holds no percentage");
   end Test_Ids;

   ---------------------------------------------------------------------
   --  Immediates using bit 30 stay immediates
   ---------------------------------------------------------------------

   type Ref_List is array (Positive range <>) of Value_Ref;

   procedure Test_Immediates is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      O     : Value_Ref;
      Z     : Value_Ref;
      Line  : Value_Ref;
      Big   : constant Order_Value := 2 ** 30 + 5;
      Span  : constant Grid_Line_Value := Grid_Line (Number => 7, Span => True);
   begin
      Section ("an immediate with bit 30 set is no local reference");
      VA.Enter (A, Saved);
      O := Intern (Big);
      Z := Intern (Z_Index_Value'(Z_Index_Value'Last - 1));
      Line := Intern (Span);
      VA.Leave (Saved);
      for R of Ref_List'[O, Z, Line] loop
         Assert (Adi.CSS_Styles.Testing.Bits (R) in 2 ** 30 .. 2 ** 31 - 1,
                 "bit 30 set, bit 31 clear (got " & Img (Adi.CSS_Styles.Testing.Bits (R)) & ")");
         Assert (VA.Arena_Of (R) = VA.Global, "reads as global");
      end loop;
      VA.Release (A);
      Assert (Order_Of (O) = Big, "order reads back past the release");
      Assert (Z_Index_Of (Z) = Z_Index_Value'Last - 1, "z-index reads back");
      Assert (Grid_Line_Of (Line) = Span, "a spanning line reads back");
   end Test_Immediates;

   ---------------------------------------------------------------------
   --  What names an arena's value goes to that arena
   ---------------------------------------------------------------------

   procedure Test_Taint is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      T     : CSS_Text_Id;
      Grad  : Background_Image_Value;
      L     : Length_Value;
      Stops : Gradient_Stop_Array;
      Set   : Grid_Line_Set := Unnamed_Lines;
      List  : Grid_Track_List;
   begin
      Section ("a value naming an arena's value goes to the arena");
      Stops (1) := Gradient_Stop_Auto (C (Green));
      Stops (2) := Gradient_Stop_Auto (C (Yellow));
      VA.Enter (A, Saved);
      T := Intern_Text ("taint");
      Grad := Linear_Gradient (12.0, Stops, 2);
      VA.Leave (Saved);
      Assert (VA.Arena_Of (Grad.Gradient) = A, "the gradient is the arena's");
      Assert (VA.Parse_Calc ("calc(50% + 1px)", L, A), "calc() parses");
      Assert (VA.Target = VA.Global, "the scope is global again");

      Assert (VA.Arena_Of (Intern (Font_Family_Value'(Kind => By_Name, Name => T))) = A,
              "a font family naming the arena's text");
      Assert (VA.Arena_Of (Intern (Grad)) = A, "a background naming the arena's gradient");
      Assert (VA.Arena_Of (Intern (L)) = A, "a calc() length of the arena's");
      Assert (VA.Arena_Of (Intern (Size_Value'(Kind => Fixed, Size => L))) = A,
              "a size holding it");
      Assert (VA.Arena_Of (Intern (CSS_Box (Px (1), L))) = A, "a box holding it");
      Assert (VA.Arena_Of (Intern (Margin (L))) = A, "a margin holding it");
      Assert (VA.Arena_Of (Intern (Content_Value'(Kind => Content_Text, Text => T))) = A,
              "content naming the text");
      Assert (VA.Arena_Of (Intern (Grid_Line_Value'(Number => 1, Name => T, Span => False))) = A,
              "a grid line naming it");
      Set (Column_End_Line) := (Line_Named, (Number => 0, Name => T, Span => False));
      Assert (VA.Arena_Of (Grid_Lines (Set)) = A, "a grid line set naming it");
      List.Count := 1;
      List.Names := (Names => T);
      Assert (VA.Arena_Of (Tracks_Id (List)) = A, "a track list naming it");
      Assert (VA.Arena_Of (Tracks_Id (Track_List ([Auto_Track, Fit_Content_Track (L)]))) = A
              and then VA.Arena_Of (Tracks_Id (Track_List ([Minmax_Track ((By_Length, L), (By_Flex, 1.0))])))
                         = A,
              "a track list holding a calc() length of the arena's");
      Assert (VA.Arena_Of (Tracks_Id (Track_List
                ([1 => Length_Track (Px (5.0))], Repeat => (Auto_Fill, 1, 1, (Names => T))))) = A,
              "a track list whose auto-repeat names it");
      Assert (VA.Arena_Of (Intern_Paint ((Kind => Paint_URL, Reference => T, others => <>))) = A,
              "a paint naming it");
      Assert (VA.Arena_Of (Dashes ([Px (1), L])) = A, "a dash array holding the length");
      VA.Release (A);
      Assert (Gradient_Of (Grad.Gradient) = null, "a freed gradient reads as none");
   end Test_Taint;

   ---------------------------------------------------------------------
   --  Rule sets, pools, resolving
   ---------------------------------------------------------------------

   procedure Test_Rules is
      A      : VA.Arena := VA.Open;
      Saved  : VA.Arena;
      R      : Value_Ref;
      L      : Rule_Slots;
      Global_Pool, Bound_Pool : Rule_Pool;
      Span   : Rule_Span;
      Refused : Boolean := False;
   begin
      Section ("rule sets, pools and resolving");
      --  Apply_Property interns the value again, in the scope.
      VA.Enter (A, Saved);
      R := Intern (RGBA (10, 20, 30, 0.5));
      Apply_Property (L, Prop_Color, R);
      VA.Leave (Saved);
      Assert (VA.Arena_Of (Value_Of (L, Prop_Color)) = A, "the slot names the arena");

      if Adi.Build_Profile.Is_Development then
         begin
            declare
               H : constant Rules_Handle := Intern_Rules (L) with Unreferenced;
            begin
               null;
            end;
         exception
            when Program_Error =>
               Refused := True;
         end;
         Assert (Refused, "Intern_Rules refuses a rule set naming an arena's value");

         Refused := False;
         begin
            Add (Global_Pool, L, Span);
         exception
            when Program_Error =>
               Refused := True;
         end;
         Assert (Refused, "a pool added to outside the arena's scope refuses it");
      end if;

      VA.Add (Bound_Pool, L, Span, A);
      Assert (Resolve (Bound_Pool, Span).Color = RGBA (10, 20, 30, 0.5),
              "a pool whose first set came in the arena's scope takes it and resolves it");
      Add (Bound_Pool, L, Span);
      Assert (Resolve (Bound_Pool, Span).Color = RGBA (10, 20, 30, 0.5),
              "the pool stays bound: a later set of its arena's, in any scope");
      if Adi.Build_Profile.Is_Development then
         declare
            B     : VA.Arena := VA.Open;
            Other : Rule_Slots;
         begin
            VA.Enter (B, Saved);
            Apply_Property (Other, Prop_Color, Intern (RGBA (7, 7, 7, 0.5)));
            VA.Leave (Saved);
            Refused := False;
            begin
               VA.Add (Bound_Pool, Other, Span, B);
            exception
               when Program_Error =>
                  Refused := True;
            end;
            Assert (Refused, "a pool bound to one arena refuses another's value, in its scope too");
            VA.Release (B);
         end;
      end if;

      --  A slot list given an arena's reference keeps it, in any scope.
      declare
         Copy    : Rule_Slots;
         Colors  : constant Natural := Entries (Color_Store);
         Box     : Value_Ref;
      begin
         Apply_Property (Copy, Prop_Color, R);
         Assert (Value_Of (Copy, Prop_Color) = R,
                 "Apply_Property keeps an arena's reference as it is");
         VA.Enter (A, Saved);
         Box := Intern (CSS_Box (Px (1.25), Px (2.75)));
         VA.Leave (Saved);
         Apply_Property (Copy, Prop_Padding, Box);
         Assert (VA.Arena_Of (Value_Of (Copy, Prop_Padding, Slot_Part (Edge'Pos (Top)))) = A
                 and then Length_Of (Value_Of (Copy, Prop_Padding, Slot_Part (Edge'Pos (Left))))
                            = Px (2.75),
                 "its parts go to its arena");
         Apply_Property (Copy, Prop_Border_Color, Slot_Part (Edge'Pos (Right)), R);
         Assert (Value_Of (Copy, Prop_Border_Color, Slot_Part (Edge'Pos (Right))) = R,
                 "and so does one part");
         Assert (Entries (Color_Store) = Colors, "the global colour store is untouched");
      end;

      declare
         Lines : Rule_Slots;
      begin
         Apply_Property (Lines, Prop_Grid_Area, Line_Part (Row_Start_Line),
                         Intern (Grid_Line (Number => 4)));
         declare
            In_Arena : constant Resolved_Style := VA.Resolve (Lines, A);
         begin
            Assert (VA.Arena_Of (In_Arena.Grid_Lines) = A, "Resolve interns the lines Into");
            Assert (Lines_Of (In_Arena.Grid_Lines) (Row_Start_Line).Line.Number = 4,
                    "and they read back");
         end;
         Add (Bound_Pool, Lines, Span);
         Assert (VA.Arena_Of (Resolve (Bound_Pool, Span).Grid_Lines) = A,
                 "a pool resolves into the arena it is bound to");
      end;

      declare
         Style : Resolved_Style;
         Stops : Gradient_Stop_Array;
      begin
         Stops (1) := Gradient_Stop_Auto (C (Current_Color));
         Stops (2) := Gradient_Stop_Auto (C (White));
         VA.Enter (A, Saved);
         Style.Background_Image := Linear_Gradient (90.0, Stops, 2);
         VA.Leave (Saved);
         Style.Color := C (Red);
         VA.Use_Current_Color (Style, A);
         Assert (VA.Arena_Of (Style.Background_Image.Gradient) = A,
                 "Use_Current_Color's gradient goes Into");
         Assert (Gradient_Of (Style.Background_Image.Gradient).Stops (1).Color = C (Red),
                 "with currentcolor taken");
      end;
      VA.Release (A);
   end Test_Rules;

   --  A pool binds at its first set added in an arena's scope, never
   --  outside one, and Clear unbinds it.
   procedure Test_Pool_Binding is
      A     : VA.Arena := VA.Open;
      B     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      Plain, In_A, In_B : Rule_Slots;
      Pool  : Rule_Pool;
      Span  : Rule_Span;
      Refused : Boolean := False;
   begin
      Section ("binding a pool");
      Apply_Property (Plain, Prop_Color, Intern (C (Red)));
      VA.Enter (A, Saved);
      Apply_Property (In_A, Prop_Color, Intern (RGBA (43, 44, 45, 0.5)));
      VA.Leave (Saved);
      VA.Enter (B, Saved);
      Apply_Property (In_B, Prop_Color, Intern (RGBA (46, 47, 48, 0.5)));
      VA.Leave (Saved);

      Add (Pool, Plain, Span);
      VA.Add (Pool, In_A, Span, A);
      Assert (Resolve (Pool, Span).Color = RGBA (43, 44, 45, 0.5),
              "a set added outside a scope binds nothing: the first scoped one binds");
      if Adi.Build_Profile.Is_Development then
         begin
            VA.Add (Pool, In_B, Span, B);
         exception
            when Program_Error =>
               Refused := True;
         end;
         Assert (Refused, "bound to one arena, it refuses another's");
      end if;
      Clear (Pool);
      VA.Add (Pool, In_B, Span, B);
      Assert (Resolve (Pool, Span).Color = RGBA (46, 47, 48, 0.5),
              "Clear unbinds: the next scoped set binds anew");
      Clear (Pool);
      VA.Release (A);
      VA.Release (B);
   end Test_Pool_Binding;

   ---------------------------------------------------------------------
   --  Numbers and the budget
   ---------------------------------------------------------------------

   procedure Test_Numbers is
      Held  : array (1 .. VA.Max_Live_Arenas) of VA.Arena := [others => VA.Global];
      Count : Natural := 0;
      Live  : constant Natural := VA.Live_Arenas;
      First, Again : VA.Arena;
   begin
      Section ("arena numbers go round, and run out");
      First := VA.Open;
      VA.Release (First);
      Again := VA.Open;
      Assert (Again /= First, "a released number is not the next taken");
      VA.Release (Again);

      for I in Held'Range loop
         Held (I) := VA.Open;
         exit when Held (I) = VA.Global;
         Count := Count + 1;
      end loop;
      Assert (Count = VA.Max_Live_Arenas - Live,
              "every free number opens (" & Count'Image & ")");
      Assert (VA.Open = VA.Global, "past Max_Live_Arenas Open answers the global stores");
      for A of Held loop
         VA.Release (A);
      end loop;
      Assert (VA.Live_Arenas = Live, "every one released");
   end Test_Numbers;

   procedure Test_Budget is
      A       : VA.Arena := VA.Open;
      Saved   : VA.Arena;
      Last    : CSS_Text_Id := No_CSS_Text;
      Taken   : Natural := 0;
      Texts   : constant Natural := Interned_Texts;

      function Text (K : Natural) return String is
        (K'Image & [1 .. Max_CSS_Text_Length - 12 => 'x']);
   begin
      Section ("an arena's byte budget");
      VA.Enter (A, Saved);
      for K in 1 .. VA.Max_Arena_Bytes / Max_CSS_Text_Length loop
         Last := Intern_Text (Text (K));
         exit when Last = No_CSS_Text;
         Taken := Taken + 1;
      end loop;
      VA.Leave (Saved);
      Assert (Last = No_CSS_Text, "a text past the budget is refused (" & Taken'Image & " taken)");
      Assert (VA.Refused (A) = 1, "and counted");
      Assert (VA.Value_Bytes (A) <= VA.Max_Arena_Bytes, "within the budget");
      Assert (Interned_Texts = Texts, "the global text store is untouched");

      --  The budget is the arena's, every store's.
      declare
         Stops : Gradient_Stop_Array;
         L     : Length_Value;
         R     : Value_Ref;
         Set   : Grid_Line_Set := Unnamed_Lines;
      begin
         Stops (1) := Gradient_Stop_Auto (C (Olive));
         Stops (2) := Gradient_Stop_Auto (C (Navy));
         Set (Row_Start_Line) := (Line_Named, Grid_Line (Number => 77, Span => True));
         VA.Enter (A, Saved);
         --  What the texts left, taken by colours.
         for K in 1 .. 1_000 loop
            R := Intern (RGBA (K mod 256, K / 256, 4, 0.5));
            exit when Color_Of (R) = C (Transparent);
         end loop;
         Assert (Color_Of (R) = C (Transparent), "a colour past the budget reads as none");
         Assert (Linear_Gradient (5.0, Stops, 2).Kind = No_Image, "a gradient is refused");
         Assert (Dashes ([Px (9), Px (2), Px (1), Px (5)]) = No_Dashes, "a dash list is refused");
         Assert (Intern_Paint ((Kind => Paint_Color, Color => RGBA (9, 9, 9, 0.5))) = No_Paint,
                 "a paint is refused");
         Assert (Grid_Lines (Set) = No_Grid_Lines, "a grid line set is refused");
         declare
            Read : constant Boolean := Adi.CSS_Calc.Parse ("calc(10% + 3px)", L);
         begin
            Assert (not Read and then L = Zero_Length, "a calc() expression is refused");
         end;
         VA.Leave (Saved);
         Assert (VA.Refused (A) = 7, "each counted (" & VA.Refused (A)'Image & ")");
      end;

      --  A refusal leaves the text store as it was: no index entry, span
      --  or character of the refused text; asked again, it is refused
      --  again and counted again.
      declare
         Count, Keys, Chars, Count_2, Keys_2, Chars_2 : Natural;
         Bytes : constant Natural := VA.Value_Bytes (A);
      begin
         VA.Text_Figures (A, Count, Keys, Chars);
         Assert (Count = Taken and then Keys = Count,
                 "the refused text left no index entry:" & Count'Image & Keys'Image);
         VA.Enter (A, Saved);
         Last := Intern_Text (Text (Taken + 1));
         VA.Leave (Saved);
         VA.Text_Figures (A, Count_2, Keys_2, Chars_2);
         Assert (Last = No_CSS_Text and then VA.Refused (A) = 8,
                 "the same text asked again is refused again, counted (" & VA.Refused (A)'Image & ")");
         Assert (Count_2 = Count and then Keys_2 = Keys and then Chars_2 = Chars
                 and then VA.Value_Bytes (A) = Bytes,
                 "and the store and the charge are as they were");
      end;
      VA.Release (A);

   end Test_Budget;

   ---------------------------------------------------------------------
   --  A text refused at the budget leaves nothing: a smaller text that
   --  still fits takes the next index, and the refused one asked again is
   --  refused again, never answered with the smaller one's index.
   ---------------------------------------------------------------------

   procedure Test_Refused_Text is
      --  Room left, after texts of Length fill an arena past its budget:
      --  enough for a text of at least eight characters (2 * 8 + 150).
      Room_Needed : constant := 2 * 8 + 150;
   begin
      Section ("a refused text leaves no entry another text could answer for");
      for Length in reverse 3_000 .. 4_000 loop
         declare
            A       : VA.Arena := VA.Open;
            Saved   : VA.Arena;
            Last    : CSS_Text_Id := No_CSS_Text;
            Taken   : Natural := 0;

            function Text (K : Natural) return String is
              (Img (Long_Long_Integer (K + 1_000_000)) & [1 .. Length => 'r']);
         begin
            VA.Enter (A, Saved);
            loop
               Last := Intern_Text (Text (Taken + 1));
               exit when Last = No_CSS_Text;
               Taken := Taken + 1;
            end loop;
            VA.Leave (Saved);
            if VA.Max_Arena_Bytes - VA.Value_Bytes (A) >= Room_Needed then
               declare
                  Room  : constant Natural := VA.Max_Arena_Bytes - VA.Value_Bytes (A);
                  Small : constant String := [1 .. (Room - 150) / 2 => 's'];
                  Bytes : constant Natural := VA.Value_Bytes (A);
                  S, T  : CSS_Text_Id;
                  Count, Keys, Chars : Natural;
               begin
                  VA.Enter (A, Saved);
                  S := Intern_Text (Small);
                  T := Intern_Text (Text (Taken + 1));
                  VA.Leave (Saved);
                  VA.Text_Figures (A, Count, Keys, Chars);
                  Assert (S /= No_CSS_Text and then Text_Of (S) = Small,
                          "a smaller text after the refusal fits");
                  Assert (T = No_CSS_Text, "the refused text asked again is refused again");
                  Assert (Text_Of (T) /= Small, "and never answers as the smaller one");
                  Assert (VA.Refused (A) = 2, "both refusals counted (" & VA.Refused (A)'Image & ")");
                  Assert (Count = Taken + 1 and then Keys = Count
                          and then VA.Value_Bytes (A) = Bytes + 2 * Small'Length + 150,
                          "the store holds the texts taken and the smaller one alone:"
                          & Count'Image & Keys'Image);
               end;
               VA.Release (A);
               return;
            end if;
            VA.Release (A);
         end;
      end loop;
      Assert (False, "a fill leaving room for a smaller text was found");
   end Test_Refused_Text;

   ---------------------------------------------------------------------
   --  An arena's calc() table names its expressions by number: several
   --  read back each its own, an equal one answers the number it has, a
   --  number past what the table holds (a released arena's, taken again
   --  by one holding fewer; zero; the largest) reads as calc(0px), never
   --  out of bounds, and one within it the new arena's own expression.
   ---------------------------------------------------------------------

   procedure Test_Calc_Table is
      function Leaf (Part : Length_Value) return Float is
        (case Part.Unit is
            when Pct => Part.Amount * 2.0,
            when Em  => Part.Amount * 16.0,
            when others => Part.Amount);

      function Value (L : Length_Value) return Float is
        (Adi.CSS_Calc.Evaluate (L, Leaf'Access));

      type Case_Text is record
         Text  : Unbounded_String;
         Value : Float;
         Index : Natural;
      end record;
      function U (S : String) return Unbounded_String renames To_Unbounded_String;
      Cases : constant array (1 .. 6) of Case_Text :=
        [(U ("calc(100% - 3px)"), 197.0, 1),
         (U ("calc(50% + 2em)"), 132.0, 2),
         (U ("calc(100% - (2em + 3px))"), 165.0, 3),
         (U ("min(10%, 3px + 1em)"), 19.0, 4),
         (U ("calc(50% + 2em)"), 132.0, 2),
         (U ("max(5px, 30% - 1em)"), 44.0, 5)];
      L      : array (Cases'Range) of Length_Value;
      A      : VA.Arena := VA.Open;
      Number : constant VA.Arena := A;
      Held   : array (1 .. VA.Max_Live_Arenas) of VA.Arena := [others => VA.Global];
      N      : Natural := 0;
      Again  : VA.Arena;
      Fresh  : Length_Value;
      Nodes, Exprs : Natural;
   begin
      Section ("an arena's calc() expressions by number");
      for K in Cases'Range loop
         Assert (VA.Parse_Calc (To_String (Cases (K).Text), L (K), A)
                 and then L (K).Unit = Calc and then VA.Arena_Of (L (K)) = A,
                 To_String (Cases (K).Text) & ": parsed into the arena");
         Assert (VA.Calc_Index (L (K)) = Cases (K).Index,
                 To_String (Cases (K).Text) & ": expression" & Cases (K).Index'Image
                 & " (got" & VA.Calc_Index (L (K))'Image & ")");
      end loop;
      Assert (L (5) = L (2), "an equal expression is the same length");
      for K in Cases'Range loop
         Assert (abs (Value (L (K)) - Cases (K).Value) < 0.001,
                 To_String (Cases (K).Text) & ": reads its own value (" & Value (L (K))'Image & ")");
      end loop;
      Adi.CSS_Calc.Testing.Table_Figures (Natural (A), Nodes, Exprs);
      Assert (Exprs = 5, "the table holds five expressions:" & Exprs'Image);
      Assert (Adi.CSS_Calc.Image (VA.Calc_Length (A, 0)) = "calc(0px)"
              and then Value (VA.Calc_Length (A, 0)) = 0.0,
              "index zero reads as calc(0px)");
      Assert (Adi.CSS_Calc.Image (VA.Calc_Length (A, 6)) = "calc(0px)"
              and then Adi.CSS_Calc.Image (VA.Calc_Length (A, 2 ** 20 - 1)) = "calc(0px)",
              "one past the last, and the largest index, read as calc(0px)");

      --  The number taken again, by an arena holding one expression.
      VA.Release (A);
      loop
         Again := VA.Open;
         exit when Again = Number or else Again = VA.Global;
         N := N + 1;
         Held (N) := Again;
      end loop;
      Assert (Again = Number, "the number comes back");
      Assert (VA.Parse_Calc ("calc(7px + 1em)", Fresh, Again) and then VA.Calc_Index (Fresh) = 1,
              "the new arena's first expression");
      Assert (Adi.CSS_Calc.Image (L (3)) = "calc(0px)" and then Value (L (3)) = 0.0
              and then Adi.CSS_Calc.Image (L (6)) = "calc(0px)",
              "a kept length past what the new arena holds reads as calc(0px)");
      Assert (abs (Value (L (1)) - 23.0) < 0.001,
              "one within it reads the new arena's own expression (" & Value (L (1))'Image & ")");
      for K in 2 .. 4 loop
         Assert (VA.Parse_Calc ("calc(" & Img (Long_Long_Integer (K)) & "px + 1em)", Fresh, Again),
                 "the new arena takes more");
      end loop;
      Assert (abs (Value (L (4)) - 20.0) < 0.001,
              "a kept length reads the new arena's expression at its number (" & Value (L (4))'Image & ")");
      VA.Release (Again);
      for K in 1 .. N loop
         VA.Release (Held (K));
      end loop;
   end Test_Calc_Table;

   --  At the budget a refused calc() expression leaves the table as it
   --  was: its nodes, its expressions, the arena's charge.
   procedure Test_Calc_Refused is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      Pad   : constant String (1 .. 4_000) := [others => 'p'];
      K     : Natural := 0;
      T     : CSS_Text_Id;
      R     : Value_Ref;
      L     : Length_Value;
      Nodes, Exprs, Nodes_2, Exprs_2 : Natural;
   begin
      Section ("a calc() expression refused at the budget leaves the table as it was");
      Assert (VA.Parse_Calc ("calc(50% - 1px)", L, A), "an expression first");
      VA.Enter (A, Saved);
      loop
         K := K + 1;
         T := Intern_Text (Img (Long_Long_Integer (K)) & Pad);
         exit when T = No_CSS_Text;
      end loop;
      loop
         K := K + 1;
         R := Intern (RGBA (K mod 256, K / 256 mod 256, 3, 0.5));
         exit when Color_Of (R) = C (Transparent);
      end loop;
      VA.Leave (Saved);
      declare
         Refused : constant Natural := VA.Refused (A);
         Bytes   : constant Natural := VA.Value_Bytes (A);
      begin
         Adi.CSS_Calc.Testing.Table_Figures (Natural (A), Nodes, Exprs);
         Assert (not VA.Parse_Calc ("calc(100% - (2em + 3px))", L, A),
                 "a new expression is refused");
         Adi.CSS_Calc.Testing.Table_Figures (Natural (A), Nodes_2, Exprs_2);
         Assert (Nodes_2 = Nodes and then Exprs_2 = Exprs and then Exprs = 1,
                 "the table holds what it held:" & Nodes'Image & Exprs'Image & Nodes_2'Image
                 & Exprs_2'Image);
         Assert (VA.Value_Bytes (A) = Bytes and then VA.Refused (A) = Refused + 1,
                 "the charge is unchanged, the refusal counted");
      end;
      VA.Release (A);
   end Test_Calc_Refused;

   ---------------------------------------------------------------------
   --  The edges of the layout, a number taken again
   ---------------------------------------------------------------------

   --  Decode only: no arena is filled to 2**20 - 1 entries, the byte
   --  budget refusing long before (Adi.Value_Arenas asserts it at
   --  compile time), so the per-type cap is a guard no test reaches.
   procedure Test_Edges is
      Last : constant Long_Long_Integer :=
        2 ** 31 + 2 ** 30 + 1_023 * 2 ** 20 + (2 ** 20 - 1);
      R    : constant Value_Ref := Adi.CSS_Styles.Testing.Ref_Of_Bits (Last);
   begin
      Section ("arena 1,023, index 2**20 - 1");
      Assert (Integer (VA.Arena_Of (R)) = 1_023, "the last arena number decodes");
      Assert (Color_Of (R) = C (Transparent) and then Size_Of (R) = Default_Size,
              "an arena not open, and an index past its store, read as none");
      Assert (Text_Of (CSS_Text_Id (Last - 2 ** 31)) = "", "a text id there reads as empty");
   end Test_Edges;

   --  A number is taken again once every other free one has been. A
   --  reference kept from the released arena then reads the new arena's
   --  value at its index: wrong, but within the new arena's store.
   procedure Test_Reuse is
      First, Again, Saved : VA.Arena;
      Held_Others : array (1 .. VA.Max_Live_Arenas) of VA.Arena := [others => VA.Global];
      N      : Natural := 0;
      Stale, Fresh : Value_Ref;
   begin
      Section ("a number taken again, and a reference kept from before");
      First := VA.Open;
      VA.Enter (First, Saved);
      Stale := Intern (RGBA (11, 12, 13, 0.5));
      VA.Leave (Saved);
      declare
         Number : constant VA.Arena := First;
         Free   : Natural;
      begin
         VA.Release (First);
         Free := VA.Max_Live_Arenas - VA.Live_Arenas;
         Assert (Color_Of (Stale) = C (Transparent), "released: reads as none");
         loop
            Again := VA.Open;
            exit when Again = Number or else Again = VA.Global;
            N := N + 1;
            Held_Others (N) := Again;
         end loop;
         Assert (Again = Number,
                 "the number comes back after every other free one (" & N'Image & " between)");
         Assert (N = Free - 1, "every other free number was taken first");
      end;
      VA.Enter (Again, Saved);
      Fresh := Intern (RGBA (21, 22, 23, 0.5));
      VA.Leave (Saved);
      Assert (Fresh = Stale, "the new arena's first value has the stale reference's bits");
      Assert (Color_Of (Stale) = RGBA (21, 22, 23, 0.5),
              "so the stale reference reads the new arena's value");
      VA.Release (Again);
      for K in 1 .. N loop
         VA.Release (Held_Others (K));
      end loop;
   end Test_Reuse;

   ---------------------------------------------------------------------
   --  The parser's entry points
   ---------------------------------------------------------------------

   procedure Test_Parser is
      A     : VA.Arena := VA.Open;
      Sheet : Adi.CSS_Parser.Rule_Sheet;
      OK    : Boolean;
      Slots : Rule_Slots;
   begin
      Section ("a parse interns Into");
      Slots := VA.Declaration_Slots ("color", "rgba(1, 2, 3, 0.25)", A);
      Assert (VA.Arena_Of (Value_Of (Slots, Prop_Color)) = A
              and then Color_Of (Value_Of (Slots, Prop_Color)) = RGBA (1, 2, 3, 0.25),
              "Declaration_Slots");
      Slots := VA.Declaration_Slots ("font-family", "Arena Mono", A);
      Assert (VA.Arena_Of (Font_Family_Of (Value_Of (Slots, Prop_Font_Family)).Name) = A,
              "its text goes there too");
      VA.Load_Rules
        (Sheet,
         "p { color: rgba(4, 5, 6, 0.25); width: calc(100% - 7px);"
         & " background-image: linear-gradient(red, blue) }",
         OK, A);
      Assert (OK and then Adi.CSS_Parser.Written_Count (Sheet) = 1, "Load_Rules reads the sheet");
      declare
         W : constant Rule_Slots := Adi.CSS_Parser.Written_Slots (Sheet, 1);
      begin
         Assert (VA.Arena_Of (Value_Of (W, Prop_Color)) = A, "its colour is the arena's");
         Assert (VA.Arena_Of (Size_Of (Value_Of (W, Prop_Width)).Size) = A,
                 "its calc() width is the arena's");
         Assert (VA.Arena_Of (Value_Of (W, Prop_Width)) = A, "and so is the size holding it");
         Assert (VA.Arena_Of (Background_Image_Of (Value_Of (W, Prop_Background_Image)).Gradient)
                 = A, "its gradient is the arena's");
      end;
      Assert (VA.Target = VA.Global, "the scope is global after the parse");
      VA.Release (A);
   end Test_Parser;

   ---------------------------------------------------------------------
   --  Every reader of a text a value names, through an arena and after
   --  it: written by the parser into the arena, read off the resolved
   --  style.
   ---------------------------------------------------------------------

   procedure Test_Text_Readers is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      S     : Resolved_Style;
      Areas : Grid_Areas_Value;
      Area  : Grid_Area_Value;
      Names : Grid_Line_Names_Value;
      T     : CSS_Text_Id;
   begin
      Section ("every text reader answers a local id");
      S := VA.Resolve
        (Merge (Merge (Merge (VA.Declaration_Slots ("background-image", "url(arena/bg.png)", A),
                              VA.Declaration_Slots ("list-style-type", """arena-marker""", A)),
                       Merge (VA.Declaration_Slots ("list-style-image", "url(arena/li.png)", A),
                              VA.Declaration_Slots ("content", """arena-content""", A))),
                Merge (Merge (VA.Declaration_Slots ("mask-image", "url(arena/mask.png)", A),
                              VA.Declaration_Slots ("grid-template-areas", """x y""", A)),
                       VA.Declaration_Slots ("grid-template-rows", "[arena-row] 1px", A))),
         A);
      VA.Enter (A, Saved);
      Areas := Grid_Areas ("p q");
      Area := Grid_Area ("arena-cell");
      Names := Line_Names ("[n1] [n2]");
      T := Intern_Text ("arena words");
      VA.Leave (Saved);
      Assert (S.Background_Image.Kind = Url_Image
              and then VA.Arena_Of (S.Background_Image.URI) = A
              and then Text_Of (S.Background_Image.URI) = "arena/bg.png", "a url() background");
      Assert (S.List_Style_Type.Kind = List_Style_Custom_String
              and then VA.Arena_Of (S.List_Style_Type.Marker) = A
              and then Text_Of (S.List_Style_Type.Marker) = "arena-marker", "a list marker");
      Assert (S.List_Style_Image.Kind = List_Image_URL
              and then VA.Arena_Of (S.List_Style_Image.URI) = A
              and then Text_Of (S.List_Style_Image.URI) = "arena/li.png", "a list image");
      Assert (S.Content.Kind = Content_Text and then VA.Arena_Of (S.Content.Text) = A
              and then Text_Of (S.Content.Text) = "arena-content", "generated content");
      Assert (S.Mask_Image.Kind = Url_Image and then VA.Arena_Of (S.Mask_Image.URI) = A
              and then Text_Of (S.Mask_Image.URI) = "arena/mask.png", "a mask image");
      Assert (VA.Arena_Of (S.Grid_Template_Areas.Template) = A
              and then Text_Of (S.Grid_Template_Areas) /= "", "grid template areas");
      Assert (VA.Arena_Of (S.Row_Tracks) = A
              and then VA.Arena_Of (Grid_Row_Tracks (S).Names.Names) = A
              and then Text_Of (Grid_Row_Tracks (S).Names) = "1 arena-row",
              "grid row line names");
      Assert (VA.Arena_Of (Areas.Template) = A and then Text_Of (Areas) /= ""
              and then VA.Arena_Of (Area.Name) = A and then Text_Of (Area) = "arena-cell"
              and then VA.Arena_Of (Names.Names) = A and then Text_Of (Names) /= ""
              and then VA.Arena_Of (T) = A and then Text_Of (T) = "arena words",
              "the text values' own readers");
      VA.Release (A);
      Assert (Text_Of (S.Background_Image.URI) = "" and then Text_Of (S.List_Style_Type.Marker) = ""
              and then Text_Of (S.List_Style_Image.URI) = "" and then Text_Of (S.Content.Text) = ""
              and then Text_Of (S.Mask_Image.URI) = "" and then Text_Of (S.Grid_Template_Areas) = ""
              and then Grid_Row_Tracks (S) = Default_Grid_Track_List and then Text_Of (Areas) = ""
              and then Text_Of (Area) = "" and then Text_Of (Names) = "" and then Text_Of (T) = "",
              "released, each reads as empty");
   end Test_Text_Readers;

   After : Global_Counts;
   ---------------------------------------------------------------------
   --  The routing documents use: under an arena's scope every kind goes
   --  to the arena, text too; outside any, every kind goes to the global
   --  stores.
   ---------------------------------------------------------------------

   procedure Test_Routing is
      A      : VA.Arena := VA.Open;
      Saved  : VA.Arena;
      Stops  : Gradient_Stop_Array;
      Set    : Grid_Line_Set := Unnamed_Lines;
      L      : Length_Value;
      Grad   : Background_Image_Value;
      T      : CSS_Text_Id;
      P      : Paint_Id;
      Counts : constant Global_Counts := Take;

      --  One value of each kind, each new to every store, from Seed.
      procedure Each_Kind (Seed : Natural; Where : VA.Arena; Label : String) is
         N : constant Float := Float (Seed);
      begin
         Assert (VA.Arena_Of (Intern (RGBA (31, 41, Seed, 0.37))) = Where,
                 Label & ": a colour");
         --  Outside, the length the last section finds held.
         Assert (VA.Arena_Of (Intern (Px (N - 30.75))) = Where, Label & ": a length");
         Assert (VA.Arena_Of (Intern (Size_Value'(Kind => Fixed, Size => Px (N + 31.25))))
                   = Where, Label & ": a size");
         Assert (VA.Arena_Of (Intern (CSS_Box (Px (N + 1.5), Px (2.5)))) = Where,
                 Label & ": a box");
         Assert (VA.Arena_Of (Intern (Box_Shadow_Value'(Offset_X => Px (N + 2.5), others => <>)))
                   = Where, Label & ": a shadow");
         Assert (VA.Arena_Of (Intern (Line_Height_Value'(Kind => LH_Number,
                                                          Multiplier => N + 1.5)))
                   = Where, Label & ": a line height");
         Assert (VA.Arena_Of (Intern (Order_Value (-Seed - 3))) = Where, Label & ": an order");
         Assert (VA.Arena_Of (Intern (Margin (Px (N + 0.75)))) = Where, Label & ": a margin");
         T := Intern_Text ("routing-text-" & Img (Long_Long_Integer (Seed)));
         Assert (VA.Arena_Of (T) = Where, Label & ": a text");
         Assert (VA.Arena_Of (Intern (Font_Family_Value'(Kind => By_Name, Name => T))) = Where,
                 Label & ": a font family naming it");
         Assert (VA.Arena_Of (Intern (Background_Image_URL
                                        ("routing-" & Img (Long_Long_Integer (Seed)) & ".png")))
                   = Where, Label & ": a url() background");
         Stops (1) := Gradient_Stop_Auto (RGB (31, 41, Seed));
         Stops (2) := Gradient_Stop_Auto (C (Red));
         Grad := Linear_Gradient (N, Stops, 2);
         Assert (VA.Arena_Of (Grad.Gradient) = Where, Label & ": a gradient");
         Assert (VA.Arena_Of (Intern (Grad)) = Where, Label & ": the background naming it");
         Assert (VA.Arena_Of (Intern_Paint ((Kind => Paint_Color, Color => RGB (31, 41, Seed))))
                   = Where, Label & ": a paint");
         P := Intern_Paint ((Kind => Paint_URL, Reference => T, others => <>));
         Assert (VA.Arena_Of (P) = Where
                 and then Text_Of (Paint_Of (P).Reference)
                            = "routing-text-" & Img (Long_Long_Integer (Seed)),
                 Label & ": a paint naming the text");
         Assert (VA.Arena_Of (Dashes ([Px (N), Px (41.5)])) = Where, Label & ": a dash list");
         Set (Row_Start_Line) := (Line_Named, (Number => 0, Name => T, Span => False));
         Assert (VA.Arena_Of (Grid_Lines (Set)) = Where, Label & ": a grid line set");
         Assert (VA.Arena_Of (Intern (Grid_Line_Value'(Number => 1, Name => T, Span => False)))
                   = Where, Label & ": a grid line");
         L := Adi.CSS_Calc.Calc (Adi.CSS_Calc."-" (Adi.CSS_Calc."+" (Pct (N)),
                                                   Adi.CSS_Calc."+" (Px (41.25))));
         Assert (VA.Arena_Of (L) = Where, Label & ": a calc() expression");
         Assert (VA.Arena_Of (Intern (Size_Value'(Kind => Fixed, Size => L))) = Where,
                 Label & ": a size naming it");
      end Each_Kind;
   begin
      Section ("under an arena's scope every kind goes to the arena");
      VA.Enter (A, Saved);
      Each_Kind (31, A, "in scope");
      VA.Leave (Saved);
      declare
         Now : constant Global_Counts := Take;
      begin
         Assert (Now = Counts, "no global store grew");
      end;

      Section ("outside any, every kind goes to the global stores");
      Each_Kind (32, VA.Global, "outside");
      declare
         Now : constant Global_Counts := Take;

         function Grown return String is
            Result : Unbounded_String;
         begin
            for S in Value_Store_Name loop
               if Now.Values (S) /= Counts.Values (S) then
                  Append (Result, " " & Store_Key (S));
               end if;
            end loop;
            return To_String (Result);
         end Grown;
      begin
         Assert (Now.Texts = Counts.Texts + 2
                 and then Now.Gradients = Counts.Gradients + 1
                 and then Now.Paints = Counts.Paints + 2
                 and then Now.Dashes = Counts.Dashes + 1
                 and then Now.Calc > Counts.Calc
                 and then (for all S in Value_Store_Name =>
                             (if S in Color_Store | Length_Store | Size_Store | Box_Store
                                    | Shadow_Store | Line_Height_Store | Order_Store
                                    | Margin_Store | Font_Family_Store
                                    | Background_Image_Store | Grid_Line_Store
                                    | Grid_Line_Set_Store | Paint_Store
                              then Now.Values (S) > Counts.Values (S)
                              else Now.Values (S) = Counts.Values (S))),
                 "the global stores took each:" & Grown & Now.Texts'Image & Counts.Texts'Image
                 & Now.Paints'Image & Counts.Paints'Image);
      end;
      --  The global store: a held text interned again, and one past the
      --  length a value carries, leave it as it was.
      declare
         Count, Keys, Chars, Count_2, Keys_2, Chars_2 : Natural;
      begin
         VA.Text_Figures (VA.Global, Count, Keys, Chars);
         Assert (Keys = Count, "the global index names each text once");
         Assert (Intern_Text ("routing-text-32") = T
                 and then Intern_Text ([1 .. Max_CSS_Text_Length + 1 => 'y']) = No_CSS_Text,
                 "a held text is found, one too long refused");
         VA.Text_Figures (VA.Global, Count_2, Keys_2, Chars_2);
         Assert (Count_2 = Count and then Keys_2 = Keys and then Chars_2 = Chars,
                 "and the global text store is as it was");
      end;
      VA.Release (A);
      Assert (Gradient_Of (Grad.Gradient) /= null, "a global gradient outlives the arena");
   end Test_Routing;

begin
   Start_Suite ("Value Arena Test");
   Before := Take;

   Test_Readers;
   Test_Ids;
   Test_Immediates;
   Test_Taint;
   Test_Rules;
   Test_Pool_Binding;
   Test_Numbers;
   Test_Budget;
   Test_Refused_Text;
   Test_Calc_Table;
   Test_Calc_Refused;
   Test_Edges;
   Test_Reuse;
   Test_Parser;
   Test_Text_Readers;

   Section ("the global stores");
   After := Take;
   for S in Value_Store_Name loop
      Assert (After.Values (S) = Before.Values (S),
              Store_Key (S) & ": nothing local reached the global store ("
              & Before.Values (S)'Image & " ->" & After.Values (S)'Image & ")");
   end loop;
   Assert (After.Texts = Before.Texts, "text");
   Assert (After.Gradients = Before.Gradients, "gradients");
   Assert (After.Paints = Before.Paints, "paints");
   Assert (After.Dashes = Before.Dashes, "dash arrays");
   Assert (After.Calc = Before.Calc, "calc()");
   Assert (VA.Live_Arenas = 0, "every arena released");

   Test_Routing;

   Section ("with no arena named, the global stores");
   declare
      Lines : Rule_Slots;
      Set_Before : constant Natural := Interned_Grid_Line_Sets;
   begin
      Apply_Property (Lines, Prop_Grid_Area, Line_Part (Row_Start_Line),
                      Intern (Grid_Line (Number => 9)));
      Assert (VA.Arena_Of (Resolve (Lines).Grid_Lines) = VA.Global
              and then Interned_Grid_Line_Sets = Set_Before + 1,
              "Resolve with no Into interns the lines globally");
   end;
   Assert (VA.Arena_Of (Intern (Px (1.25))) = VA.Global
           and then Entries (Length_Store) = Before.Values (Length_Store) + 1,
           "a value naming nothing local, interned with no scope, is global");
   Finish;
end Value_Arena_Test;
