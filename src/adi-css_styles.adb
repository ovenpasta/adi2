--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Strings.Hash;
with Ada.Unchecked_Deallocation;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Build_Profile;
with Adi.Intern_Trace;
with Adi.Value_Arenas.Styles;
with Adi.Log;

package body Adi.CSS_Styles is

   package Char renames Ada.Characters.Handling;
   package Stats renames Store_Statistics;
   use all type Stats.Value_Store_Name;
   use type Adi.Intern_Trace.Hook;

   --  The figures Store_Statistics reports, completed with the stores.
   function Store_Entries (Store : Stats.Value_Store_Name) return Natural;
   function Store_Entry_Bytes (Store : Stats.Value_Store_Name) return Natural;
   function Store_Held_Bytes (Store : Stats.Value_Store_Name) return Natural;

   package body Store_Statistics is

      function Entries (Store : Value_Store_Name) return Natural is
        (Store_Entries (Store));

      function Entry_Bytes (Store : Value_Store_Name) return Natural is
        (Store_Entry_Bytes (Store));

      function Held_Bytes (Store : Value_Store_Name) return Natural is
        (Store_Held_Bytes (Store));

      function Store_Key (Store : Value_Store_Name) return String is
         Image : constant String := Char.To_Lower (Store'Image);
      begin
         if Store = Paint_Store then
            return "paints";
         end if;
         return Image (Image'First .. Image'Last - String'("_store")'Length);
      end Store_Key;

   end Store_Statistics;

   --  Tells Adi.Intern_Trace of an intern, once the store has answered.
   procedure Trace
     (Store : String; Digest : Ada.Containers.Hash_Type; Index : Natural)
     with Inline is
   begin
      if Adi.Build_Profile.Is_Development
        and then Adi.Intern_Trace.Current /= null
      then
         Adi.Intern_Trace.Current (Store, Digest, Index);
      end if;
   end Trace;

   Current_Resolver : Font_Name_Resolver := null;

   procedure Set_Font_Name_Resolver (Resolver : Font_Name_Resolver) is
   begin
      Current_Resolver := Resolver;
   end Set_Font_Name_Resolver;

   -------------------------------------------------
   -- Text store
   -------------------------------------------------

   --  One character blob, one span per entry, and an index from the
   --  text to its id, so interning text already held is a hash rather
   --  than a walk over the spans.
   type Text_Span is record
      First  : Positive := 1;
      Length : Natural  := 0;
   end record;

   package Span_Vectors is new Ada.Containers.Vectors
     (Positive, Text_Span);

   package Text_Index_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => CSS_Text_Id,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   --  The index a text store answers with: the id itself in the global
   --  store, the index part of a local id in an arena's.
   type Text_Store is limited record
      Chars : Unbounded_String;
      Spans : Span_Vectors.Vector;
      Index : Text_Index_Maps.Map;
   end record;

   --  What the trace is told of a text, held or refused.
   procedure Trace_Text (Text : String; Id : Natural) with Inline is
   begin
      if Adi.Build_Profile.Is_Development
        and then Adi.Intern_Trace.Current /= null
      then
         Trace ("text", Ada.Strings.Hash (Text), Id);
      end if;
   end Trace_Text;

   function Text_Count (S : Text_Store) return Natural is (S.Spans.Last_Index);

   --  What one text of Length characters costs an arena: the characters,
   --  once in the blob and once as the index's key, and the heap an entry
   --  takes besides (Arenas.Entry_Overhead).
   function Text_Cost (Length : Natural) return Natural is
     (2 * Length + Arenas.Entry_Overhead);

   function Text_Bytes (S : Text_Store) return Natural is
     (2 * Length (S.Chars)
      + S.Spans.Last_Index
        * (Text_Span'Max_Size_In_Storage_Elements
           + CSS_Text_Id'Max_Size_In_Storage_Elements));

   --  Text's index in S, added when S does not hold it, hashed once.
   --  Charged is told the text's index were it added, and answers
   --  whether it may be; zero when not. The index entry goes in first,
   --  which is the one lookup; whatever then refuses or fails (Charged
   --  saying no, an exception while the characters and the span are
   --  appended) takes the entry out and truncates the two append-only
   --  vectors back, so S is exactly as it was before the call.
   generic
      with function Charged (Count : Natural) return Boolean;
   function Intern_In_Store (S : in out Text_Store; Text : String) return Natural;

   function Intern_In_Store (S : in out Text_Store; Text : String) return Natural is
      Position : Text_Index_Maps.Cursor;
      Inserted : Boolean;
      Spans    : constant Natural := S.Spans.Last_Index;
      Chars    : constant Natural := Length (S.Chars);

      procedure Undo is
      begin
         if Length (S.Chars) > Chars then
            Delete (S.Chars, Chars + 1, Length (S.Chars));
         end if;
         if S.Spans.Last_Index > Spans then
            S.Spans.Set_Length (Ada.Containers.Count_Type (Spans));
         end if;
         S.Index.Delete (Position);
      end Undo;
   begin
      S.Index.Insert (Text, CSS_Text_Id (Spans + 1), Position, Inserted);
      if not Inserted then
         return Natural (Text_Index_Maps.Element (Position));
      end if;
      begin
         if not Charged (Spans) then
            Undo;
            return 0;
         end if;
         Append (S.Chars, Text);
         S.Spans.Append
           (Text_Span'(First  => Chars + 1,
                       Length => Text'Length));
      exception
         when others =>
            Undo;
            raise;
      end;
      return S.Spans.Last_Index;
   end Intern_In_Store;

   --  The text at Index in S; "" past what S holds.
   function Text_At (S : Text_Store; Index : Natural) return String is
   begin
      if Index = 0 or else Index > S.Spans.Last_Index then
         return "";
      end if;

      declare
         Span : constant Text_Span := S.Spans.Element (Index);
      begin
         return Slice (S.Chars, Span.First, Span.First + Span.Length - 1);
      end;
   end Text_At;

   -------------------------------------------------
   -- Values built over interned text
   -------------------------------------------------

   function Background_Image_URL (URI : String) return Background_Image_Value is
      Id : constant CSS_Text_Id := Intern_Text (URI);
   begin
      if Id = No_CSS_Text then
         return (Kind => No_Image);
      end if;
      return (Kind => Url_Image, URI => Id);
   end Background_Image_URL;

   function Grid_Areas (Normal : String) return Grid_Areas_Value is
     (if Normal = "" then No_Grid_Areas else (Template => Intern_Text (Normal)));

   function Grid_Area (Name : String) return Grid_Area_Value is
     (if Name = "" then No_Grid_Area else (Name => Intern_Text (Name)));

   function Line_Names (Normal : String) return Grid_Line_Names_Value is
     (if Normal = "" then No_Line_Names else (Names => Intern_Text (Normal)));

   function Text_Of (V : Grid_Line_Names_Value) return String is
     (Text_Of (V.Names));

   function Grid_Line
     (Number : Integer := 0; Name : String := ""; Span : Boolean := False)
      return Grid_Line_Value is
     ((Number => Number,
       Name   => (if Name = "" then No_CSS_Text else Intern_Text (Name)),
       Span   => Span));

   function Area_Lines (Area : Grid_Area_Value) return Grid_Line_Set is
     ([others => (State => Line_Named,
                  Line  => (Name => Area.Name, others => <>))]);

   function Text_Of (V : Grid_Areas_Value) return String is
     (Text_Of (V.Template));

   function Text_Of (V : Grid_Area_Value) return String is
     (Text_Of (V.Name));

   function List_Image (URI : String) return List_Style_Image_Value is
      Id : constant CSS_Text_Id := Intern_Text (URI);
   begin
      if Id = No_CSS_Text then
         return No_List_Image;
      end if;
      return (Kind => List_Image_URL, URI => Id);
   end List_Image;

   function List_String (Text : String) return List_Style_Type_Value is
     ((Kind => List_Style_Custom_String, Marker => Intern_Text (Text)));

   --  Whether text a style is asked to carry fits, said once for the
   --  four helpers below and for the composer's text setters. An empty
   --  URL is refused by the callers rather than here, and silently, as
   --  Adi.CSS_Parser refuses it.
   function Text_Fits_Style (Text : String; Property : String)
     return Boolean is
   begin
      if Text'Length <= Max_CSS_Text_Length then
         return True;
      end if;

      Adi.Log.Warning
        ("CSS " & Property & " text of" & Natural'Image (Text'Length)
         & " characters exceeds the" & Natural'Image (Max_CSS_Text_Length)
         & " a style value carries; the property is left unset");
      return False;
   end Text_Fits_Style;

   --  The four helpers a style is written with. Each leaves the
   --  property unset where Adi.CSS_Parser leaves the declaration out,
   --  so the chain, the aggregate and a parsed sheet carry the same
   --  thing for the same text.
   function Set_Font_Family (Name : String) return Opt_Font.Optional is
     (if Text_Fits_Style (Name, "font-family")
      then Opt_Font.Val ((Kind => By_Name, Name => Intern_Text (Name)))
      else Opt_Font.Unset);

   function Set_Bg_Image (URI : String) return Opt_Bg_Image.Optional is
     (if URI'Length > 0 and then Text_Fits_Style (URI, "background-image")
      then Opt_Bg_Image.Val (Background_Image_URL (URI))
      else Opt_Bg_Image.Unset);

   function Set_List_Type (Marker : String)
     return Opt_List_Style_Type.Optional is
     (if Text_Fits_Style (Marker, "list-style-type")
      then Opt_List_Style_Type.Val (List_String (Marker))
      else Opt_List_Style_Type.Unset);

   function Set_Grid_Areas (Normal : String) return Opt_Grid_Areas.Optional is
     (if Normal = "" then Opt_Grid_Areas.Val (No_Grid_Areas)
      elsif Text_Fits_Style (Normal, "grid-template-areas")
      then Opt_Grid_Areas.Val (Grid_Areas (Normal))
      else Opt_Grid_Areas.Unset);

   function Set_Grid_Area (Name : String) return Opt_Grid_Area.Optional is
     (if Name = "" then Opt_Grid_Area.Val (No_Grid_Area)
      elsif Text_Fits_Style (Name, "grid-area")
      then Opt_Grid_Area.Val (Grid_Area (Name))
      else Opt_Grid_Area.Unset);

   function Set_List_Image (URI : String)
     return Opt_List_Style_Image.Optional is
     (if URI'Length > 0 and then Text_Fits_Style (URI, "list-style-image")
      then Opt_List_Style_Image.Val (List_Image (URI))
      else Opt_List_Style_Image.Unset);

   -------------------------------------------------
   -- Linear_Gradient
   -------------------------------------------------

   --  A gradient is held by handle, and a handle is what equality on
   --  the enclosing style compares. Two equal gradients must therefore
   --  be one handle, or a style carrying one is unequal to its own
   --  copy: it interns twice, and a source handed its own configuration
   --  again restyles every widget bound to it.
   --
   --  The store is grouped by digest like a value store. The angle and
   --  stop positions are floats, where equal values need not share their
   --  bits, so the digest reads them through Value_Hash.Num, which takes
   --  equal floats to one key, and equality settles a bucket. Each value
   --  is allocated apart, so Gradient_Of's reference outlives the
   --  store's growth.
   type Linear_Gradient_Ref is access Linear_Gradient_Value;

   package Gradient_Vectors is new Ada.Containers.Vectors
     (Positive, Linear_Gradient_Ref);
   package Gradient_Index_Vectors is new Ada.Containers.Vectors
     (Positive, Positive);

   function Gradient_Key (H : Ada.Containers.Hash_Type)
     return Ada.Containers.Hash_Type is (H);

   package Gradient_Index_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Ada.Containers.Hash_Type,
      Element_Type    => Gradient_Index_Vectors.Vector,
      Hash            => Gradient_Key,
      Equivalent_Keys => Ada.Containers."=",
      "="             => Gradient_Index_Vectors."=");

   type Gradient_Store is limited record
      Refs  : Gradient_Vectors.Vector;
      Index : Gradient_Index_Maps.Map;
   end record;

   Gradients_Full_Reported : Boolean := False;

   --  The stop array is a fixed sixteen slots of which Stop_Count are
   --  live, so two gradients that agree are the ones whose live stops
   --  agree. Comparing the whole array would make sharing depend on how
   --  each caller happened to pad it.
   function Same_Gradient (A, B : Linear_Gradient_Value) return Boolean is
   begin
      if A.Stop_Count /= B.Stop_Count or else A.Angle /= B.Angle then
         return False;
      end if;

      for I in 1 .. A.Stop_Count loop
         if A.Stops (I) /= B.Stops (I) then
            return False;
         end if;
      end loop;

      return True;
   end Same_Gradient;

   --  Over what Same_Gradient compares, so equal gradients digest alike.
   function Gradient_Digest
     (H : Ada.Containers.Hash_Type; V : Linear_Gradient_Value)
      return Ada.Containers.Hash_Type
   is
      use Value_Hash;
      Result : Digest :=
        Mix (Mix (H, Num (V.Angle)), Digest (V.Stop_Count));
   begin
      for I in 1 .. V.Stop_Count loop
         Result := Mix (Mix (Add (Result, V.Stops (I).Color),
                             Num (V.Stops (I).Position)),
                        Boolean'Pos (V.Stops (I).Has_Pos));
      end loop;
      return Result;
   end Gradient_Digest;

   --  The index of the pointer S holds equal to V, digesting to Key; zero
   --  when S holds none.
   function Find_Gradient
     (S : Gradient_Store; V : Linear_Gradient_Value; Key : Ada.Containers.Hash_Type)
      return Natural
   is
      use Gradient_Index_Maps;
      Bucket : constant Cursor := S.Index.Find (Key);
   begin
      if Has_Element (Bucket) then
         for I of Element (Bucket) loop
            if Same_Gradient (S.Refs (I).all, V) then
               return I;
            end if;
         end loop;
      end if;
      return 0;
   end Find_Gradient;

   --  V, which S does not hold, allocated and added: its index.
   function Add_Gradient
     (S : in out Gradient_Store; V : Linear_Gradient_Value;
      Key : Ada.Containers.Hash_Type) return Positive
   is
      use Gradient_Index_Maps;
      Bucket : constant Cursor := S.Index.Find (Key);
   begin
      S.Refs.Append (new Linear_Gradient_Value'(V));
      if Has_Element (Bucket) then
         S.Index.Reference (Bucket).Append (S.Refs.Last_Index);
      else
         declare
            Fresh : Gradient_Index_Vectors.Vector;
         begin
            Fresh.Append (S.Refs.Last_Index);
            S.Index.Insert (Key, Fresh);
         end;
      end if;
      return S.Refs.Last_Index;
   end Add_Gradient;

   --  The values, the pointer vector's capacity and the index's buckets,
   --  nodes and index vectors. Allocator headers are not in it.
   function Gradient_Bytes (S : Gradient_Store) return Natural is
      Link  : constant Natural := Standard'Address_Size / 8;
      Bytes : Natural :=
        Natural (S.Refs.Length)
          * Linear_Gradient_Value'Max_Size_In_Storage_Elements
        + Natural (S.Refs.Capacity) * Link
        + Natural (S.Index.Capacity) * Link;
   begin
      for Ids of S.Index loop
         Bytes := Bytes
           + Ada.Containers.Hash_Type'Max_Size_In_Storage_Elements
           + Gradient_Index_Vectors.Vector'Max_Size_In_Storage_Elements + Link
           + Natural (Ids.Capacity) * Positive'Max_Size_In_Storage_Elements;
      end loop;
      return Bytes;
   end Gradient_Bytes;

   Gradient_Cost : constant Natural :=
     Linear_Gradient_Value'Max_Size_In_Storage_Elements + Arenas.Entry_Overhead;

   -------------------------------------------------
   -- Get_Border_Radius_Px
   -------------------------------------------------

   function Overlay (Base, Override : Gap_Value) return Gap_Value is
      --  A uniform value names both axes, so it simply replaces Base.
      function Row_Of (G : Gap_Value) return Length_Value is
        (if G.Kind = Gap_Uniform then G.All_Gap else G.Row_Gap);
      function Col_Of (G : Gap_Value) return Length_Value is
        (if G.Kind = Gap_Uniform then G.All_Gap else G.Column_Gap);
      function Names_Row (G : Gap_Value) return Boolean is
        (G.Kind = Gap_Uniform or else G.Has_Row);
      function Names_Col (G : Gap_Value) return Boolean is
        (G.Kind = Gap_Uniform or else G.Has_Column);

      Row      : constant Length_Value :=
        (if Names_Row (Override) then Row_Of (Override) else Row_Of (Base));
      Col      : constant Length_Value :=
        (if Names_Col (Override) then Col_Of (Override) else Col_Of (Base));
      Has_R    : constant Boolean :=
        Names_Row (Override) or else Names_Row (Base);
      Has_C    : constant Boolean :=
        Names_Col (Override) or else Names_Col (Base);
   begin
      if Has_R and then Has_C and then Row = Col then
         return Gap (Row);
      end if;
      return (Kind       => Gap_Separate,
              Row_Gap    => Row,
              Column_Gap => Col,
              Has_Row    => Has_R,
              Has_Column => Has_C);
   end Overlay;

   -------------------------------------------------
   -- Per-side rule values
   -------------------------------------------------

   function Set (V : CSS_Box_Value) return Opt_Edge_Lengths is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Length.Val (V.All_Sides)];
         when Axis =>
            return [Top | Bottom => Opt_Length.Val (V.Vertical),
                    Left | Right => Opt_Length.Val (V.Horizontal)];
         when Per_Side =>
            return [for E in Edge => Opt_Length.Val (V.Sides (E))];
      end case;
   end Set;

   function Set (V : Border_Width_Value) return Opt_Edge_Lengths is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Length.Val (V.All_Edges)];
         when Per_Edge =>
            return [for E in Edge => Opt_Length.Val (V.Edges (E))];
      end case;
   end Set;

   function Set (V : Border_Color_Value) return Opt_Edge_Colors is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Edge_Color.Val (V.All_Edges)];
         when Per_Edge =>
            return [for E in Edge => Opt_Edge_Color.Val (V.Edges (E))];
      end case;
   end Set;

   function Set (V : Border_Style_Value) return Opt_Edge_Styles is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Edge_Style.Val (V.All_Edges)];
         when Per_Edge =>
            return [for E in Edge => Opt_Edge_Style.Val (V.Edges (E))];
      end case;
   end Set;

   function Set (V : Border_Radius_Value) return Opt_Corner_Lengths is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Length.Val (V.All_Corners)];
         when Per_Corner =>
            return [for C in Corner => Opt_Length.Val (V.Corners (C))];
      end case;
   end Set;

   --  The narrowest of the equivalent shapes, so that two rule sets that
   --  say the same thing compare equal in the resolved-style caches.

   function To_Margin (O : Opt_Margin_Sides) return Margin_Sides is
   begin
      return [for E in Edge => Opt_Margin.Resolve (O (E))];
   end To_Margin;

   function Set_Margin (V : CSS_Box_Value) return Opt_Margin_Sides is
   begin
      case V.Kind is
         when Gap_Uniform =>
            return [others => Opt_Margin.Val (Margin (V.All_Sides))];
         when Axis =>
            return [Top | Bottom => Opt_Margin.Val (Margin (V.Vertical)),
                    Left | Right => Opt_Margin.Val (Margin (V.Horizontal))];
         when Per_Side =>
            return [for E in Edge => Opt_Margin.Val (Margin (V.Sides (E)))];
      end case;
   end Set_Margin;

   function Narrow_Box (S : CSS_Box_Sides) return CSS_Box_Value is
   begin
      if S (Top) = S (Right) and then S (Right) = S (Bottom)
        and then S (Bottom) = S (Left)
      then
         return CSS_Box (S (Top));
      elsif S (Top) = S (Bottom) and then S (Left) = S (Right) then
         return CSS_Box (S (Top), S (Right));
      end if;
      return CSS_Box (S (Top), S (Right), S (Bottom), S (Left));
   end Narrow_Box;

   function To_Box (O : Opt_Edge_Lengths) return CSS_Box_Value is
     (Narrow_Box ([for E in Edge => Opt_Length.Resolve (O (E))]));

   --  An edge's used width: none under a style of none or hidden, else
   --  the width given, else medium.
   function Used_Border_Width
     (Width : Length_Value; Given : Boolean; Style : Border_Style_Kind)
      return Length_Value is
     (if Style in None_Style | Hidden then Zero_Length
      elsif Given then Width
      else Medium_Width);

   function Narrow_Border_Width (S : Edge_Lengths) return Border_Width_Value is
   begin
      if S (Top) = S (Right) and then S (Right) = S (Bottom)
        and then S (Bottom) = S (Left)
      then
         return Border_Width (S (Top));
      end if;
      return Border_Width (S (Top), S (Right), S (Bottom), S (Left));
   end Narrow_Border_Width;

   function To_Border_Width
     (O : Opt_Edge_Lengths; Styles : Opt_Edge_Styles) return Border_Width_Value
   is
     (Narrow_Border_Width
        ([for E in Edge =>
            Used_Border_Width
              ((if Opt_Length.Is_Set (O (E)) then O (E).Value else Zero_Length),
               Opt_Length.Is_Set (O (E)),
               Opt_Edge_Style.Resolve (Styles (E)))]));

   function Narrow_Border_Color (S : Edge_Colors) return Border_Color_Value is
   begin
      if S (Top) = S (Right) and then S (Right) = S (Bottom)
        and then S (Bottom) = S (Left)
      then
         return Border_Color (S (Top));
      end if;
      return Border_Color (S (Top), S (Right), S (Bottom), S (Left));
   end Narrow_Border_Color;

   function To_Border_Color (O : Opt_Edge_Colors) return Border_Color_Value is
     (Narrow_Border_Color ([for E in Edge => Opt_Edge_Color.Resolve (O (E))]));

   function Narrow_Border_Style (S : Edge_Styles) return Border_Style_Value is
   begin
      if S (Top) = S (Right) and then S (Right) = S (Bottom)
        and then S (Bottom) = S (Left)
      then
         return Border_Style (S (Top));
      end if;
      return Border_Style (S (Top), S (Right), S (Bottom), S (Left));
   end Narrow_Border_Style;

   function To_Border_Style (O : Opt_Edge_Styles) return Border_Style_Value is
     (Narrow_Border_Style ([for E in Edge => Opt_Edge_Style.Resolve (O (E))]));

   function Narrow_Radius (S : Corner_Radii) return Border_Radius_Value is
   begin
      if S (Top_Left) = S (Top_Right) and then S (Top_Right) = S (Bottom_Right)
        and then S (Bottom_Right) = S (Bottom_Left)
      then
         return Radius (S (Top_Left));
      end if;
      return Radius (S (Top_Left), S (Top_Right),
                     S (Bottom_Right), S (Bottom_Left));
   end Narrow_Radius;

   function To_Border_Radius (O : Opt_Corner_Lengths) return Border_Radius_Value is
     (Narrow_Radius ([for C in Corner => Opt_Length.Resolve (O (C))]));

   function Get_Border_Radius_Px (R : Border_Radius_Value) return Corner_Pixels is
      --  An expression's number names it, and is no radius:
      --  Adi.Layout_Util.Resolve_Border_Radius_Px evaluates it.
      function Raw (L : Length_Value) return Float is
        (if L.Unit = Calc then 0.0 else L.Amount);
   begin
      case R.Kind is
         when Gap_Uniform =>
            declare
               V : constant Float := Raw (R.All_Corners);
            begin
               return (V, V, V, V);
            end;
         when Per_Corner =>
            return (
               Top_Left     => Raw (R.Corners (Top_Left)),
               Top_Right    => Raw (R.Corners (Top_Right)),
               Bottom_Right => Raw (R.Corners (Bottom_Right)),
               Bottom_Left  => Raw (R.Corners (Bottom_Left)));
      end case;
   end Get_Border_Radius_Px;

   type RGB_Entry is record
      R, G, B : Natural;
   end record;

   Named_Color_RGB : constant array (Named_Color) of RGB_Entry :=
     [
      Black => (R => 0, G => 0, B => 0),
      White => (R => 255, G => 255, B => 255),
      Red => (R => 255, G => 0, B => 0),
      Green => (R => 0, G => 128, B => 0),
      Blue => (R => 0, G => 0, B => 255),
      Yellow => (R => 255, G => 255, B => 0),
      Orange => (R => 255, G => 165, B => 0),
      Purple => (R => 128, G => 0, B => 128),
      Gray => (R => 128, G => 128, B => 128),
      Light_Gray => (R => 211, G => 211, B => 211),
      Dark_Gray => (R => 169, G => 169, B => 169),
      Silver => (R => 192, G => 192, B => 192),
      Maroon => (R => 128, G => 0, B => 0),
      Fuchsia => (R => 255, G => 0, B => 255),
      Lime => (R => 0, G => 255, B => 0),
      Olive => (R => 128, G => 128, B => 0),
      Navy => (R => 0, G => 0, B => 128),
      Teal => (R => 0, G => 128, B => 128),
      Aqua => (R => 0, G => 255, B => 255),
      Alice_Blue => (R => 240, G => 248, B => 255),
      Antique_White => (R => 250, G => 235, B => 215),
      Aqua_Marine => (R => 127, G => 255, B => 212),
      Azure => (R => 240, G => 255, B => 255),
      Beige => (R => 245, G => 245, B => 220),
      Bisque => (R => 255, G => 228, B => 196),
      Blanched_Almond => (R => 255, G => 235, B => 205),
      Blue_Violet => (R => 138, G => 43, B => 226),
      Brown => (R => 165, G => 42, B => 42),
      Burly_Wood => (R => 222, G => 184, B => 135),
      Cadet_Blue => (R => 95, G => 158, B => 160),
      Chartreuse => (R => 127, G => 255, B => 0),
      Chocolate => (R => 210, G => 105, B => 30),
      Coral => (R => 255, G => 127, B => 80),
      Cornflower_Blue => (R => 100, G => 149, B => 237),
      Corn_Silk => (R => 255, G => 248, B => 220),
      Crimson => (R => 220, G => 20, B => 60),
      Cyan => (R => 0, G => 255, B => 255),
      Dark_Blue => (R => 0, G => 0, B => 139),
      Dark_Cyan => (R => 0, G => 139, B => 139),
      Dark_Goldenrod => (R => 184, G => 134, B => 11),
      Dark_Green => (R => 0, G => 100, B => 0),
      Dark_Khaki => (R => 189, G => 183, B => 107),
      Dark_Magenta => (R => 139, G => 0, B => 139),
      Dark_Olive_Green => (R => 85, G => 107, B => 47),
      Dark_Orange => (R => 255, G => 140, B => 0),
      Dark_Orchid => (R => 153, G => 50, B => 204),
      Dark_Red => (R => 139, G => 0, B => 0),
      Dark_Salmon => (R => 233, G => 150, B => 122),
      Dark_Sea_Green => (R => 143, G => 188, B => 143),
      Dark_Slate_Blue => (R => 72, G => 61, B => 139),
      Dark_Slate_Gray => (R => 47, G => 79, B => 79),
      Dark_Slate_Grey => (R => 47, G => 79, B => 79),
      Dark_Turquoise => (R => 0, G => 206, B => 209),
      Dark_Violet => (R => 148, G => 0, B => 211),
      Deep_Pink => (R => 255, G => 20, B => 147),
      Deep_Sky_Blue => (R => 0, G => 191, B => 255),
      Dim_Gray => (R => 105, G => 105, B => 105),
      Dim_Grey => (R => 105, G => 105, B => 105),
      Dodger_Blue => (R => 30, G => 144, B => 255),
      Fire_Brick => (R => 178, G => 34, B => 34),
      Floral_White => (R => 255, G => 250, B => 240),
      Forest_Green => (R => 34, G => 139, B => 34),
      Gainsboro => (R => 220, G => 220, B => 220),
      Ghost_White => (R => 248, G => 248, B => 255),
      Gold => (R => 255, G => 215, B => 0),
      Goldenrod => (R => 218, G => 165, B => 32),
      Green_Yellow => (R => 173, G => 255, B => 47),
      Honey_Dew => (R => 240, G => 255, B => 240),
      Hot_Pink => (R => 255, G => 105, B => 180),
      Indian_Red => (R => 205, G => 92, B => 92),
      Indigo => (R => 75, G => 0, B => 130),
      Ivory => (R => 255, G => 255, B => 240),
      Khaki => (R => 240, G => 230, B => 140),
      Lavender => (R => 230, G => 230, B => 250),
      Lavender_Blush => (R => 255, G => 240, B => 245),
      Lawn_Green => (R => 124, G => 252, B => 0),
      Lemon_Chiffon => (R => 255, G => 250, B => 205),
      Light_Blue => (R => 173, G => 216, B => 230),
      Light_Coral => (R => 240, G => 128, B => 128),
      Light_Cyan => (R => 224, G => 255, B => 255),
      Light_Goldenrod_Yellow => (R => 250, G => 250, B => 210),
      Light_Green => (R => 144, G => 238, B => 144),
      Light_Pink => (R => 255, G => 182, B => 193),
      Light_Salmon => (R => 255, G => 160, B => 122),
      Light_Sea_Green => (R => 32, G => 178, B => 170),
      Light_Sky_Blue => (R => 135, G => 206, B => 250),
      Light_Slate_Gray => (R => 119, G => 136, B => 153),
      Light_Slate_Grey => (R => 119, G => 136, B => 153),
      Light_Steel_Blue => (R => 176, G => 196, B => 222),
      Light_Yellow => (R => 255, G => 255, B => 224),
      Lime_Green => (R => 50, G => 205, B => 50),
      Linen => (R => 250, G => 240, B => 230),
      Magenta => (R => 255, G => 0, B => 255),
      Medium_Aqua_Marine => (R => 102, G => 205, B => 170),
      Medium_Blue => (R => 0, G => 0, B => 205),
      Medium_Orchid => (R => 186, G => 85, B => 211),
      Medium_Purple => (R => 147, G => 112, B => 219),
      Medium_Sea_Green => (R => 60, G => 179, B => 113),
      Medium_Slate_Blue => (R => 123, G => 104, B => 238),
      Medium_Spring_Green => (R => 0, G => 250, B => 154),
      Medium_Turquoise => (R => 72, G => 209, B => 204),
      Medium_Violet_Red => (R => 199, G => 21, B => 133),
      Midnight_Blue => (R => 25, G => 25, B => 112),
      Mint_Cream => (R => 245, G => 255, B => 250),
      Misty_Rose => (R => 255, G => 228, B => 225),
      Moccasin => (R => 255, G => 228, B => 181),
      Navajo_White => (R => 255, G => 222, B => 173),
      Old_Lace => (R => 253, G => 245, B => 230),
      Olive_Drab => (R => 107, G => 142, B => 35),
      Orange_Red => (R => 255, G => 69, B => 0),
      Orchid => (R => 218, G => 112, B => 214),
      Pale_Goldenrod => (R => 238, G => 232, B => 170),
      Pale_Green => (R => 152, G => 251, B => 152),
      Pale_Turquoise => (R => 175, G => 238, B => 238),
      Pale_Violet_Red => (R => 219, G => 112, B => 147),
      Papaya_Whip => (R => 255, G => 239, B => 213),
      Peach_Puff => (R => 255, G => 218, B => 185),
      Peru => (R => 205, G => 133, B => 63),
      Pink => (R => 255, G => 192, B => 203),
      Plum => (R => 221, G => 160, B => 221),
      Powder_Blue => (R => 176, G => 224, B => 230),
      Rosy_Brown => (R => 188, G => 143, B => 143),
      Royal_Blue => (R => 65, G => 105, B => 225),
      Saddle_Brown => (R => 139, G => 69, B => 19),
      Salmon => (R => 250, G => 128, B => 114),
      Sandy_Brown => (R => 244, G => 164, B => 96),
      Sea_Green => (R => 46, G => 139, B => 87),
      Sea_Shell => (R => 255, G => 245, B => 238),
      Sienna => (R => 160, G => 82, B => 45),
      Sky_Blue => (R => 135, G => 206, B => 235),
      Slate_Blue => (R => 106, G => 90, B => 205),
      Slate_Gray => (R => 112, G => 128, B => 144),
      Slate_Grey => (R => 112, G => 128, B => 144),
      Snow => (R => 255, G => 250, B => 250),
      Spring_Green => (R => 0, G => 255, B => 127),
      Steel_Blue => (R => 70, G => 130, B => 180),
      Tan => (R => 210, G => 180, B => 140),
      Thistle => (R => 216, G => 191, B => 216),
      Tomato => (R => 255, G => 99, B => 71),
      Turquoise => (R => 64, G => 224, B => 208),
      Violet => (R => 238, G => 130, B => 238),
      Wheat => (R => 245, G => 222, B => 179),
      White_Smoke => (R => 245, G => 245, B => 245),
      Yellow_Green => (R => 154, G => 205, B => 50),
      Rebecca_Purple => (R => 102, G => 51, B => 153),
      Transparent => (R => 0, G => 0, B => 0),
      Inherit => (R => 0, G => 0, B => 0),
      Current_Color => (R => 0, G => 0, B => 0)
     ];

   type Color_Name_Ref is access constant String;

   type Name_Entry is record
      Name  : Color_Name_Ref;
      Value : Named_Color;
   end record;

   Named_Color_Name_Map : constant array (Positive range <>) of Name_Entry :=
     [
      (Name => new String'("black"), Value => Black),
      (Name => new String'("silver"), Value => Silver),
      (Name => new String'("gray"), Value => Gray),
      (Name => new String'("white"), Value => White),
      (Name => new String'("maroon"), Value => Maroon),
      (Name => new String'("red"), Value => Red),
      (Name => new String'("purple"), Value => Purple),
      (Name => new String'("fuchsia"), Value => Fuchsia),
      (Name => new String'("green"), Value => Green),
      (Name => new String'("lime"), Value => Lime),
      (Name => new String'("olive"), Value => Olive),
      (Name => new String'("yellow"), Value => Yellow),
      (Name => new String'("navy"), Value => Navy),
      (Name => new String'("blue"), Value => Blue),
      (Name => new String'("teal"), Value => Teal),
      (Name => new String'("aqua"), Value => Aqua),
      (Name => new String'("aliceblue"), Value => Alice_Blue),
      (Name => new String'("antiquewhite"), Value => Antique_White),
      (Name => new String'("aquamarine"), Value => Aqua_Marine),
      (Name => new String'("azure"), Value => Azure),
      (Name => new String'("beige"), Value => Beige),
      (Name => new String'("bisque"), Value => Bisque),
      (Name => new String'("blanchedalmond"), Value => Blanched_Almond),
      (Name => new String'("blueviolet"), Value => Blue_Violet),
      (Name => new String'("brown"), Value => Brown),
      (Name => new String'("burlywood"), Value => Burly_Wood),
      (Name => new String'("cadetblue"), Value => Cadet_Blue),
      (Name => new String'("chartreuse"), Value => Chartreuse),
      (Name => new String'("chocolate"), Value => Chocolate),
      (Name => new String'("coral"), Value => Coral),
      (Name => new String'("cornflowerblue"), Value => Cornflower_Blue),
      (Name => new String'("cornsilk"), Value => Corn_Silk),
      (Name => new String'("crimson"), Value => Crimson),
      (Name => new String'("cyan"), Value => Cyan),
      (Name => new String'("darkblue"), Value => Dark_Blue),
      (Name => new String'("darkcyan"), Value => Dark_Cyan),
      (Name => new String'("darkgoldenrod"), Value => Dark_Goldenrod),
      (Name => new String'("darkgray"), Value => Dark_Gray),
      (Name => new String'("darkgreen"), Value => Dark_Green),
      (Name => new String'("darkgrey"), Value => Dark_Gray),
      (Name => new String'("darkkhaki"), Value => Dark_Khaki),
      (Name => new String'("darkmagenta"), Value => Dark_Magenta),
      (Name => new String'("darkolivegreen"), Value => Dark_Olive_Green),
      (Name => new String'("darkorange"), Value => Dark_Orange),
      (Name => new String'("darkorchid"), Value => Dark_Orchid),
      (Name => new String'("darkred"), Value => Dark_Red),
      (Name => new String'("darksalmon"), Value => Dark_Salmon),
      (Name => new String'("darkseagreen"), Value => Dark_Sea_Green),
      (Name => new String'("darkslateblue"), Value => Dark_Slate_Blue),
      (Name => new String'("darkslategray"), Value => Dark_Slate_Gray),
      (Name => new String'("darkslategrey"), Value => Dark_Slate_Grey),
      (Name => new String'("darkturquoise"), Value => Dark_Turquoise),
      (Name => new String'("darkviolet"), Value => Dark_Violet),
      (Name => new String'("deeppink"), Value => Deep_Pink),
      (Name => new String'("deepskyblue"), Value => Deep_Sky_Blue),
      (Name => new String'("dimgray"), Value => Dim_Gray),
      (Name => new String'("dimgrey"), Value => Dim_Grey),
      (Name => new String'("dodgerblue"), Value => Dodger_Blue),
      (Name => new String'("firebrick"), Value => Fire_Brick),
      (Name => new String'("floralwhite"), Value => Floral_White),
      (Name => new String'("forestgreen"), Value => Forest_Green),
      (Name => new String'("gainsboro"), Value => Gainsboro),
      (Name => new String'("ghostwhite"), Value => Ghost_White),
      (Name => new String'("gold"), Value => Gold),
      (Name => new String'("goldenrod"), Value => Goldenrod),
      (Name => new String'("greenyellow"), Value => Green_Yellow),
      (Name => new String'("grey"), Value => Gray),
      (Name => new String'("honeydew"), Value => Honey_Dew),
      (Name => new String'("hotpink"), Value => Hot_Pink),
      (Name => new String'("indianred"), Value => Indian_Red),
      (Name => new String'("indigo"), Value => Indigo),
      (Name => new String'("ivory"), Value => Ivory),
      (Name => new String'("khaki"), Value => Khaki),
      (Name => new String'("lavender"), Value => Lavender),
      (Name => new String'("lavenderblush"), Value => Lavender_Blush),
      (Name => new String'("lawngreen"), Value => Lawn_Green),
      (Name => new String'("lemonchiffon"), Value => Lemon_Chiffon),
      (Name => new String'("lightblue"), Value => Light_Blue),
      (Name => new String'("lightcoral"), Value => Light_Coral),
      (Name => new String'("lightcyan"), Value => Light_Cyan),
      (Name => new String'("lightgoldenrodyellow"), Value => Light_Goldenrod_Yellow),
      (Name => new String'("lightgray"), Value => Light_Gray),
      (Name => new String'("lightgreen"), Value => Light_Green),
      (Name => new String'("lightgrey"), Value => Light_Gray),
      (Name => new String'("lightpink"), Value => Light_Pink),
      (Name => new String'("lightsalmon"), Value => Light_Salmon),
      (Name => new String'("lightseagreen"), Value => Light_Sea_Green),
      (Name => new String'("lightskyblue"), Value => Light_Sky_Blue),
      (Name => new String'("lightslategray"), Value => Light_Slate_Gray),
      (Name => new String'("lightslategrey"), Value => Light_Slate_Grey),
      (Name => new String'("lightsteelblue"), Value => Light_Steel_Blue),
      (Name => new String'("lightyellow"), Value => Light_Yellow),
      (Name => new String'("limegreen"), Value => Lime_Green),
      (Name => new String'("linen"), Value => Linen),
      (Name => new String'("magenta"), Value => Magenta),
      (Name => new String'("mediumaquamarine"), Value => Medium_Aqua_Marine),
      (Name => new String'("mediumblue"), Value => Medium_Blue),
      (Name => new String'("mediumorchid"), Value => Medium_Orchid),
      (Name => new String'("mediumpurple"), Value => Medium_Purple),
      (Name => new String'("mediumseagreen"), Value => Medium_Sea_Green),
      (Name => new String'("mediumslateblue"), Value => Medium_Slate_Blue),
      (Name => new String'("mediumspringgreen"), Value => Medium_Spring_Green),
      (Name => new String'("mediumturquoise"), Value => Medium_Turquoise),
      (Name => new String'("mediumvioletred"), Value => Medium_Violet_Red),
      (Name => new String'("midnightblue"), Value => Midnight_Blue),
      (Name => new String'("mintcream"), Value => Mint_Cream),
      (Name => new String'("mistyrose"), Value => Misty_Rose),
      (Name => new String'("moccasin"), Value => Moccasin),
      (Name => new String'("navajowhite"), Value => Navajo_White),
      (Name => new String'("oldlace"), Value => Old_Lace),
      (Name => new String'("olivedrab"), Value => Olive_Drab),
      (Name => new String'("orange"), Value => Orange),
      (Name => new String'("orangered"), Value => Orange_Red),
      (Name => new String'("orchid"), Value => Orchid),
      (Name => new String'("palegoldenrod"), Value => Pale_Goldenrod),
      (Name => new String'("palegreen"), Value => Pale_Green),
      (Name => new String'("paleturquoise"), Value => Pale_Turquoise),
      (Name => new String'("palevioletred"), Value => Pale_Violet_Red),
      (Name => new String'("papayawhip"), Value => Papaya_Whip),
      (Name => new String'("peachpuff"), Value => Peach_Puff),
      (Name => new String'("peru"), Value => Peru),
      (Name => new String'("pink"), Value => Pink),
      (Name => new String'("plum"), Value => Plum),
      (Name => new String'("powderblue"), Value => Powder_Blue),
      (Name => new String'("rosybrown"), Value => Rosy_Brown),
      (Name => new String'("royalblue"), Value => Royal_Blue),
      (Name => new String'("saddlebrown"), Value => Saddle_Brown),
      (Name => new String'("salmon"), Value => Salmon),
      (Name => new String'("sandybrown"), Value => Sandy_Brown),
      (Name => new String'("seagreen"), Value => Sea_Green),
      (Name => new String'("seashell"), Value => Sea_Shell),
      (Name => new String'("sienna"), Value => Sienna),
      (Name => new String'("skyblue"), Value => Sky_Blue),
      (Name => new String'("slateblue"), Value => Slate_Blue),
      (Name => new String'("slategray"), Value => Slate_Gray),
      (Name => new String'("slategrey"), Value => Slate_Grey),
      (Name => new String'("snow"), Value => Snow),
      (Name => new String'("springgreen"), Value => Spring_Green),
      (Name => new String'("steelblue"), Value => Steel_Blue),
      (Name => new String'("tan"), Value => Tan),
      (Name => new String'("thistle"), Value => Thistle),
      (Name => new String'("tomato"), Value => Tomato),
      (Name => new String'("turquoise"), Value => Turquoise),
      (Name => new String'("violet"), Value => Violet),
      (Name => new String'("wheat"), Value => Wheat),
      (Name => new String'("whitesmoke"), Value => White_Smoke),
      (Name => new String'("yellowgreen"), Value => Yellow_Green),
      (Name => new String'("rebeccapurple"), Value => Rebecca_Purple),
      (Name => new String'("transparent"), Value => Transparent),
      (Name => new String'("inherit"), Value => Inherit),
      (Name => new String'("currentcolor"), Value => Current_Color)
     ];

   function Is_Whitespace (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   function Lower_Trimmed (Input : String) return String is
      First : Natural;
      Last  : Natural;
   begin
      if Input'Length = 0 then
         return "";
      end if;

      First := Input'First;
      Last := Input'Last;

      while First <= Input'Last and then Is_Whitespace (Input (First)) loop
         First := First + 1;
      end loop;

      while Last >= First and then Is_Whitespace (Input (Last)) loop
         Last := Last - 1;
      end loop;

      if First > Last then
         return "";
      end if;

      declare
         Result : String (1 .. Last - First + 1);
      begin
         for I in Result'Range loop
            Result (I) := Char.To_Lower (Input (First + I - 1));
         end loop;
         return Result;
      end;
   end Lower_Trimmed;

   function Parse_Named_Color
     (Name  : String;
      Value : out Named_Color) return Boolean
   is
      Key : constant String := Lower_Trimmed (Name);
   begin
      if Key'Length = 0 then
         return False;
      end if;

      for Name_Item of Named_Color_Name_Map loop
         if Key = Name_Item.Name.all then
            Value := Name_Item.Value;
            return True;
         end if;
      end loop;

      return False;
   end Parse_Named_Color;

   -------------------------------------------------
   -- Merge and the property set
   -------------------------------------------------

   --  Both walk the slots. Converting an aggregate is what costs here,
   --  and it is what leaves Style_Rules as the form an author writes
   --  and Adi.CSS_Parser fills.
   function Merge (Base, Override : Style_Rules) return Style_Rules is
     (Rules_Of (Merge (Slots_Of (Base), Slots_Of (Override))));

   function Set_Properties (S : Style_Rules) return CSS_Property_Set is
     (Set_Properties (Slots_Of (S)));

   -------------------------------------------------
   --  Inherit_From
   -------------------------------------------------

   function Inherit_From (Parent, Child : Style_Rules) return Style_Rules is
     (Rules_Of (Inherit_From (Slots_Of (Parent), Slots_Of (Child))));

   -------------------------------------------------
   -- Resolve_Font_Family
   -------------------------------------------------

   function Resolve_Font_Family (O : Opt_Font.Optional) return Font_Handle is

      function Strip_Quotes (S : String) return String is
         First : Natural := S'First;
         Last  : Natural := S'Last;
      begin
         if S'Length >= 2 then
            if (S (First) = '"' and then S (Last) = '"')
              or else (S (First) = ''' and then S (Last) = ''')
            then
               First := First + 1;
               Last  := Last - 1;
            end if;
         end if;
         if First > Last then
            return "";
         end if;
         return S (First .. Last);
      end Strip_Quotes;

      function Trim (S : String) return String is
         F : Natural := S'First;
         L : Natural := S'Last;
      begin
         while F <= S'Last and then (S (F) = ' ' or else S (F) = ASCII.HT) loop
            F := F + 1;
         end loop;
         while L >= F and then (S (L) = ' ' or else S (L) = ASCII.HT) loop
            L := L - 1;
         end loop;
         if F > L then
            return "";
         end if;
         return S (F .. L);
      end Trim;

      function Try_Name_List (Raw : String) return Font_Handle is
         Start    : Natural := Raw'First;
         I        : Natural := Raw'First;
         In_Quote : Character := ASCII.NUL;
      begin
         if Current_Resolver = null then
            return Null_Font;
         end if;

         while I <= Raw'Last loop
            if In_Quote /= ASCII.NUL then
               if Raw (I) = In_Quote then
                  In_Quote := ASCII.NUL;
               end if;
            elsif Raw (I) = '"' or else Raw (I) = ''' then
               In_Quote := Raw (I);
            elsif Raw (I) = ',' then
               declare
                  Name : constant String :=
                    Strip_Quotes (Trim (Raw (Start .. I - 1)));
                  H    : Font_Handle;
               begin
                  if Name'Length > 0 then
                     H := Current_Resolver (Name);
                     if H /= Null_Font then
                        return H;
                     end if;
                  end if;
               end;
               Start := I + 1;
            end if;
            I := I + 1;
         end loop;

         declare
            Name : constant String :=
              Strip_Quotes (Trim (Raw (Start .. Raw'Last)));
            H    : Font_Handle;
         begin
            if Name'Length > 0 then
               H := Current_Resolver (Name);
               if H /= Null_Font then
                  return H;
               end if;
            end if;
         end;

         return Null_Font;
      end Try_Name_List;

   begin
      case O.State is
         when Opt_Font.Undefined | Opt_Font.None =>
            return Default_Font;
         when Opt_Font.Set =>
            case O.Value.Kind is
               when By_Handle =>
                  return O.Value.Handle;
               when By_Name =>
                  return Try_Name_List (Text_Of (O.Value.Name));
            end case;
      end case;
   end Resolve_Font_Family;

   -------------------------------------------------
   -- Resolve: Convert Style_Rules to Resolved_Style
   -------------------------------------------------

   function Resolve (S : Style_Rules) return Resolved_Style is
      Overflow_X    : constant Overflow_Value := Opt_Overflow.Resolve (S.Overflow_X);
      Overflow_Y    : constant Overflow_Value := Opt_Overflow.Resolve (S.Overflow_Y);
   begin
      return (
         -- Colors
         Color            => Opt_Text_Color.Resolve (S.Color),
         Background_Color => Opt_Bg_Color.Resolve (S.Background_Color),
         Background_Image => Opt_Bg_Image.Resolve (S.Background_Image),

         -- Border
         Border_Radius    => To_Border_Radius (S.Border_Radius),
         Border_Width     => To_Border_Width (S.Border_Width, S.Border_Style),
         Border_Color     => To_Border_Color (S.Border_Color),
         Border_Style     => To_Border_Style (S.Border_Style),

         -- Outline
         Outline_Width    =>
           (if Opt_Outline_Style.Resolve (S.Outline_Style) = Outline_None
            then Default_Outline_Width
            else Opt_Outline_Width.Resolve (S.Outline_Width)),
         Outline_Color    => Opt_Outline_Color.Resolve (S.Outline_Color),
         Outline_Style    => Opt_Outline_Style.Resolve (S.Outline_Style),
         Outline_Offset   => Opt_Outline_Offset.Resolve (S.Outline_Offset),

         -- Spacing
         Padding          => To_Box (S.Padding),
         Margin           => To_Margin (S.Margin),

         -- Sizing
         Width            => Opt_Size.Resolve (S.Width),
         Height           => Opt_Size.Resolve (S.Height),
         Min_Width        => Opt_Size.Resolve (S.Min_Width),
         Max_Width        => Opt_Size.Resolve (S.Max_Width),
         Min_Height       => Opt_Size.Resolve (S.Min_Height),
         Max_Height       => Opt_Size.Resolve (S.Max_Height),

         -- Typography
         Font_Size        => Opt_Font_Size.Resolve (S.Font_Size),
         Font_Family      => Resolve_Font_Family (S.Font_Family),
         Font_Weight      =>
           Computed_Weight (Opt_Font_Weight.Resolve (S.Font_Weight), Default_Font_Weight),
         Font_Style       => Opt_Font_Style.Resolve (S.Font_Style),
         Text_Decoration  => Opt_Text_Decoration.Resolve (S.Text_Decoration),
         List_Style_Type  => Opt_List_Style_Type.Resolve (S.List_Style_Type),
         List_Style_Image => Opt_List_Style_Image.Resolve (S.List_Style_Image),
         List_Style_Position => Opt_List_Style_Position.Resolve (S.List_Style_Position),
         White_Space      => Opt_White_Space.Resolve (S.White_Space),
         Direction        => Opt_Direction.Resolve (S.Direction),
         Unicode_Bidi     => Opt_Unicode_Bidi.Resolve (S.Unicode_Bidi),
         Text_Overflow    => Opt_Text_Overflow.Resolve (S.Text_Overflow),
         Text_Wrap_Mode   => Opt_Text_Wrap_Mode.Resolve (S.Text_Wrap_Mode),
         Line_Height      => Opt_Line_Height.Resolve (S.Line_Height),

         Text_Align       => Opt_Text_Align.Resolve (S.Text_Align),
         Vertical_Align   => Opt_Vertical_Align.Resolve (S.Vertical_Align),

         -- Layout
         Display          => Opt_Display.Resolve (S.Display),
         Position         => Opt_Position.Resolve (S.Position),
         Box_Sizing       => Opt_Box_Sizing.Resolve (S.Box_Sizing),
         Top              => Opt_Top.Resolve (S.Top),
         Right            => Opt_Right.Resolve (S.Right),
         Bottom           => Opt_Bottom.Resolve (S.Bottom),
         Left             => Opt_Left.Resolve (S.Left),
         --  The axes compute together (CSS Overflow 3, 3.1): beside a
         --  scroll container, visible computes to auto and clip to hidden.
         Overflow_X       => Computed_Overflow (Overflow_X, Overflow_Y),
         Overflow_Y       => Computed_Overflow (Overflow_Y, Overflow_X),
         Visibility       => Opt_Visibility.Resolve (S.Visibility),
         Float_Mode       => Opt_Float.Resolve (S.Float_Mode),
         Clear_Mode       => Opt_Clear.Resolve (S.Clear_Mode),
         Content          => Opt_Content.Resolve (S.Content),
         Background_Geometry => No_Background_Geometry,
         Mask_Image       => Opt_Bg_Image.Resolve (S.Mask_Image),
         Mask_Size        => Opt_Mask_Size.Resolve (S.Mask_Size),
         Mask_Position    => Opt_Mask_Pos.Resolve (S.Mask_Position),

         -- Visual
         Opacity          => Opt_Opacity.Resolve (S.Opacity),
         Translation      => No_Value_Ref,
         Decorations      => No_Decorations,
         Overflow_Wrap    => Default_Overflow_Wrap,
         Cursor           => Opt_Cursor.Resolve (S.Cursor),
         Box_Shadow       => Opt_Box_Shadow.Resolve (S.Box_Shadow),

         -- Object/Image
         Object_Fit       => Opt_Object_Fit.Resolve (S.Object_Fit),
         Object_Position  => Opt_Object_Pos.Resolve (S.Object_Position),

         -- Flexbox Container
         Flex_Direction   => Opt_Flex_Dir.Resolve (S.Flex_Direction),
         Flex_Wrap        => Opt_Flex_Wrap.Resolve (S.Flex_Wrap),
         Justify_Content  => Opt_Justify.Resolve (S.Justify_Content),
         Align_Items      => Opt_Align_Items.Resolve (S.Align_Items),
         Align_Content    => Opt_Align_Content.Resolve (S.Align_Content),
         Justify_Items    => Opt_Justify_Items.Resolve (S.Justify_Items),
         Gap              => Opt_Gap.Resolve (S.Gap),
         Grid_Columns       => Opt_Grid_Cols.Resolve (S.Grid_Columns),
         Grid_Rows          => Opt_Grid_Rows.Resolve (S.Grid_Rows),
         Column_Tracks      => Opt_Grid_Tracks.Resolve (S.Grid_Column_Tracks),
         Row_Tracks         => Opt_Grid_Tracks.Resolve (S.Grid_Row_Tracks),
         Auto_Columns       => Opt_Grid_Tracks.Resolve (S.Grid_Auto_Columns),
         Auto_Rows          => Opt_Grid_Tracks.Resolve (S.Grid_Auto_Rows),
         Grid_Auto_Flow     => Opt_Grid_Flow.Resolve (S.Grid_Auto_Flow),
         Grid_Template_Areas => Opt_Grid_Areas.Resolve (S.Grid_Template_Areas),

         -- Flexbox Item
         Align_Self       => Opt_Align_Self.Resolve (S.Align_Self),
         Justify_Self     => Opt_Justify_Self.Resolve (S.Justify_Self),
         Flex_Grow        => Opt_Flex_Grow.Resolve (S.Flex_Grow),
         Flex_Shrink      => Opt_Flex_Shrink.Resolve (S.Flex_Shrink),
         Flex_Basis       => Opt_Flex_Basis.Resolve (S.Flex_Basis),
         Order            => Opt_Order.Resolve (S.Order),
         Grid_Column      => Opt_Grid_Column.Resolve (S.Grid_Column),
         Grid_Row         => Opt_Grid_Row.Resolve (S.Grid_Row),
         Grid_Column_Span => Opt_Grid_Col_Span.Resolve (S.Grid_Column_Span),
         Grid_Row_Span    => Opt_Grid_Row_Span.Resolve (S.Grid_Row_Span),
         Grid_Lines       => Opt_Grid_Lines.Resolve (S.Grid_Lines),

         -- SVG painting
         Fill              => Opt_Fill.Resolve (S.Fill),
         Stroke            => Opt_Stroke.Resolve (S.Stroke),
         Stroke_Width      => Opt_Stroke_Width.Resolve (S.Stroke_Width),
         Fill_Opacity      => Opt_Fill_Opacity.Resolve (S.Fill_Opacity),
         Stroke_Opacity    => Opt_Stroke_Opacity.Resolve (S.Stroke_Opacity),
         Fill_Rule         => Opt_Fill_Rule.Resolve (S.Fill_Rule),
         Stroke_Linecap    => Opt_Stroke_Linecap.Resolve (S.Stroke_Linecap),
         Stroke_Linejoin   => Opt_Stroke_Linejoin.Resolve (S.Stroke_Linejoin),
         Stroke_Dasharray  => Opt_Stroke_Dasharray.Resolve (S.Stroke_Dasharray),
         Stroke_Dashoffset => Opt_Stroke_Dashoffset.Resolve (S.Stroke_Dashoffset),
         Stroke_Miterlimit => Opt_Stroke_Miterlimit.Resolve (S.Stroke_Miterlimit),
         Border_Collapse   => Opt_Border_Collapse.Resolve (S.Border_Collapse),
         Border_Spacing    => Opt_Border_Spacing.Resolve (S.Border_Spacing),
         Caption_Side      => Opt_Caption_Side.Resolve (S.Caption_Side),
         Z_Index           => Opt_Z_Index.Resolve (S.Z_Index),

         -- Animation
         Transition       => Opt_Transition.Resolve (S.Transition),

         Current_Colored  => No_Current_Color_Fields
      );
   end Resolve;

   procedure Copy_Property
     (P      : CSS_Property;
      Source : Resolved_Style;
      Target : in out Resolved_Style) is
   begin
      case P is
         when Prop_Color => Target.Color := Source.Color;
         when Prop_Background_Color =>
            Target.Background_Color := Source.Background_Color;
            Target.Current_Colored (CC_Background) :=
              Source.Current_Colored (CC_Background);
         when Prop_Background_Image =>
            Target.Background_Image := Source.Background_Image;
            Target.Background_Geometry := Source.Background_Geometry;
         when Prop_Border_Radius =>
            Target.Border_Radius := Source.Border_Radius;
         when Prop_Border_Width => Target.Border_Width := Source.Border_Width;
         when Prop_Border_Color =>
            Target.Border_Color := Source.Border_Color;
            for E in Edge loop
               Target.Current_Colored (Border_Field (E)) :=
                 Source.Current_Colored (Border_Field (E));
            end loop;
         when Prop_Border_Style => Target.Border_Style := Source.Border_Style;
         when Prop_Outline_Width =>
            Target.Outline_Width := Source.Outline_Width;
         when Prop_Outline_Color =>
            Target.Outline_Color := Source.Outline_Color;
            Target.Current_Colored (CC_Outline) :=
              Source.Current_Colored (CC_Outline);
         when Prop_Outline_Style =>
            Target.Outline_Style := Source.Outline_Style;
         when Prop_Outline_Offset =>
            Target.Outline_Offset := Source.Outline_Offset;
         when Prop_Padding => Target.Padding := Source.Padding;
         when Prop_Margin => Target.Margin := Source.Margin;
         when Prop_Width => Target.Width := Source.Width;
         when Prop_Height => Target.Height := Source.Height;
         when Prop_Min_Width => Target.Min_Width := Source.Min_Width;
         when Prop_Max_Width => Target.Max_Width := Source.Max_Width;
         when Prop_Min_Height => Target.Min_Height := Source.Min_Height;
         when Prop_Max_Height => Target.Max_Height := Source.Max_Height;
         when Prop_Box_Sizing => Target.Box_Sizing := Source.Box_Sizing;
         when Prop_Font_Family => Target.Font_Family := Source.Font_Family;
         when Prop_Font_Size => Target.Font_Size := Source.Font_Size;
         when Prop_Font_Weight => Target.Font_Weight := Source.Font_Weight;
         when Prop_Font_Style => Target.Font_Style := Source.Font_Style;
         when Prop_Text_Align => Target.Text_Align := Source.Text_Align;
         when Prop_Vertical_Align =>
            Target.Vertical_Align := Source.Vertical_Align;
         when Prop_Text_Decoration =>
            Target.Text_Decoration := Source.Text_Decoration;
            Target.Decorations := Source.Decorations;
         when Prop_List_Style_Type =>
            Target.List_Style_Type := Source.List_Style_Type;
         when Prop_List_Style_Image =>
            Target.List_Style_Image := Source.List_Style_Image;
         when Prop_List_Style_Position =>
            Target.List_Style_Position := Source.List_Style_Position;
         when Prop_White_Space => Target.White_Space := Source.White_Space;
         when Prop_Direction => Target.Direction := Source.Direction;
         when Prop_Unicode_Bidi => Target.Unicode_Bidi := Source.Unicode_Bidi;
         when Prop_Text_Overflow =>
            Target.Text_Overflow := Source.Text_Overflow;
         when Prop_Text_Wrap_Mode =>
            Target.Text_Wrap_Mode := Source.Text_Wrap_Mode;
         when Prop_Line_Height => Target.Line_Height := Source.Line_Height;
         when Prop_Display => Target.Display := Source.Display;
         when Prop_Position => Target.Position := Source.Position;
         when Prop_Overflow =>
            --  Shorthand metadata; the two axes carry it.
            null;
         when Prop_Overflow_X => Target.Overflow_X := Source.Overflow_X;
         when Prop_Overflow_Y => Target.Overflow_Y := Source.Overflow_Y;
         when Prop_Visibility => Target.Visibility := Source.Visibility;
         when Prop_Float => Target.Float_Mode := Source.Float_Mode;
         when Prop_Clear => Target.Clear_Mode := Source.Clear_Mode;
         when Prop_Content => Target.Content := Source.Content;
         when Prop_Mask_Image => Target.Mask_Image := Source.Mask_Image;
         when Prop_Mask_Size => Target.Mask_Size := Source.Mask_Size;
         when Prop_Mask_Position => Target.Mask_Position := Source.Mask_Position;
         when Prop_Top => Target.Top := Source.Top;
         when Prop_Right => Target.Right := Source.Right;
         when Prop_Bottom => Target.Bottom := Source.Bottom;
         when Prop_Left => Target.Left := Source.Left;
         when Prop_Opacity => Target.Opacity := Source.Opacity;
         when Prop_Transform => Target.Translation := Source.Translation;
         when Prop_Cursor => Target.Cursor := Source.Cursor;
         when Prop_Box_Shadow =>
            Target.Box_Shadow := Source.Box_Shadow;
            Target.Current_Colored (CC_Shadow) :=
              Source.Current_Colored (CC_Shadow);
         when Prop_Object_Fit => Target.Object_Fit := Source.Object_Fit;
         when Prop_Object_Position =>
            Target.Object_Position := Source.Object_Position;
         when Prop_Flex_Direction =>
            Target.Flex_Direction := Source.Flex_Direction;
         when Prop_Flex_Wrap => Target.Flex_Wrap := Source.Flex_Wrap;
         when Prop_Justify_Content =>
            Target.Justify_Content := Source.Justify_Content;
         when Prop_Align_Items => Target.Align_Items := Source.Align_Items;
         when Prop_Align_Content =>
            Target.Align_Content := Source.Align_Content;
         when Prop_Justify_Items => Target.Justify_Items := Source.Justify_Items;
         when Prop_Gap => Target.Gap := Source.Gap;
         when Prop_Grid_Columns =>
            Target.Grid_Columns := Source.Grid_Columns;
            Target.Column_Tracks := Source.Column_Tracks;
         when Prop_Grid_Rows =>
            Target.Grid_Rows := Source.Grid_Rows;
            Target.Row_Tracks := Source.Row_Tracks;
         when Prop_Grid_Template_Areas =>
            Target.Grid_Template_Areas := Source.Grid_Template_Areas;
         when Prop_Grid_Auto_Columns => Target.Auto_Columns := Source.Auto_Columns;
         when Prop_Grid_Auto_Rows => Target.Auto_Rows := Source.Auto_Rows;
         when Prop_Grid_Auto_Flow => Target.Grid_Auto_Flow := Source.Grid_Auto_Flow;
         when Prop_Align_Self => Target.Align_Self := Source.Align_Self;
         when Prop_Justify_Self => Target.Justify_Self := Source.Justify_Self;
         when Prop_Flex_Grow => Target.Flex_Grow := Source.Flex_Grow;
         when Prop_Flex_Shrink => Target.Flex_Shrink := Source.Flex_Shrink;
         when Prop_Flex_Basis => Target.Flex_Basis := Source.Flex_Basis;
         when Prop_Order => Target.Order := Source.Order;
         when Prop_Grid_Column => Target.Grid_Column := Source.Grid_Column;
         when Prop_Grid_Row => Target.Grid_Row := Source.Grid_Row;
         when Prop_Grid_Column_Span =>
            Target.Grid_Column_Span := Source.Grid_Column_Span;
         when Prop_Grid_Row_Span =>
            Target.Grid_Row_Span := Source.Grid_Row_Span;
         when Prop_Grid_Area => Target.Grid_Lines := Source.Grid_Lines;
         when Prop_Fill => Target.Fill := Source.Fill;
         when Prop_Stroke => Target.Stroke := Source.Stroke;
         when Prop_Stroke_Width => Target.Stroke_Width := Source.Stroke_Width;
         when Prop_Fill_Opacity => Target.Fill_Opacity := Source.Fill_Opacity;
         when Prop_Stroke_Opacity => Target.Stroke_Opacity := Source.Stroke_Opacity;
         when Prop_Fill_Rule => Target.Fill_Rule := Source.Fill_Rule;
         when Prop_Stroke_Linecap => Target.Stroke_Linecap := Source.Stroke_Linecap;
         when Prop_Stroke_Linejoin => Target.Stroke_Linejoin := Source.Stroke_Linejoin;
         when Prop_Stroke_Dasharray => Target.Stroke_Dasharray := Source.Stroke_Dasharray;
         when Prop_Stroke_Dashoffset => Target.Stroke_Dashoffset := Source.Stroke_Dashoffset;
         when Prop_Stroke_Miterlimit => Target.Stroke_Miterlimit := Source.Stroke_Miterlimit;
         when Prop_Border_Collapse => Target.Border_Collapse := Source.Border_Collapse;
         when Prop_Border_Spacing => Target.Border_Spacing := Source.Border_Spacing;
         when Prop_Caption_Side => Target.Caption_Side := Source.Caption_Side;
         when Prop_Overflow_Wrap => Target.Overflow_Wrap := Source.Overflow_Wrap;
         when Prop_Z_Index => Target.Z_Index := Source.Z_Index;
         when Prop_Transition => Target.Transition := Source.Transition;
      end case;
   end Copy_Property;

   function Property_Differs
     (P : CSS_Property; L, R : Resolved_Style) return Boolean is
   begin
      case P is
         when Prop_Color => return L.Color /= R.Color;
         when Prop_Background_Color =>
            return L.Background_Color /= R.Background_Color;
         when Prop_Background_Image =>
            return L.Background_Image /= R.Background_Image
              or else L.Background_Geometry /= R.Background_Geometry;
         when Prop_Border_Radius => return L.Border_Radius /= R.Border_Radius;
         when Prop_Border_Width => return L.Border_Width /= R.Border_Width;
         when Prop_Border_Color => return L.Border_Color /= R.Border_Color;
         when Prop_Border_Style => return L.Border_Style /= R.Border_Style;
         when Prop_Outline_Width => return L.Outline_Width /= R.Outline_Width;
         when Prop_Outline_Color => return L.Outline_Color /= R.Outline_Color;
         when Prop_Outline_Style => return L.Outline_Style /= R.Outline_Style;
         when Prop_Outline_Offset =>
            return L.Outline_Offset /= R.Outline_Offset;
         when Prop_Padding => return L.Padding /= R.Padding;
         when Prop_Margin => return L.Margin /= R.Margin;
         when Prop_Width => return L.Width /= R.Width;
         when Prop_Height => return L.Height /= R.Height;
         when Prop_Min_Width => return L.Min_Width /= R.Min_Width;
         when Prop_Max_Width => return L.Max_Width /= R.Max_Width;
         when Prop_Min_Height => return L.Min_Height /= R.Min_Height;
         when Prop_Max_Height => return L.Max_Height /= R.Max_Height;
         when Prop_Box_Sizing => return L.Box_Sizing /= R.Box_Sizing;
         when Prop_Font_Family => return L.Font_Family /= R.Font_Family;
         when Prop_Font_Size => return L.Font_Size /= R.Font_Size;
         when Prop_Font_Weight => return L.Font_Weight /= R.Font_Weight;
         when Prop_Font_Style => return L.Font_Style /= R.Font_Style;
         when Prop_Text_Align => return L.Text_Align /= R.Text_Align;
         when Prop_Vertical_Align =>
            return L.Vertical_Align /= R.Vertical_Align;
         when Prop_Text_Decoration =>
            return L.Text_Decoration /= R.Text_Decoration or else L.Decorations /= R.Decorations;
         when Prop_List_Style_Type =>
            return L.List_Style_Type /= R.List_Style_Type;
         when Prop_List_Style_Image =>
            return L.List_Style_Image /= R.List_Style_Image;
         when Prop_List_Style_Position =>
            return L.List_Style_Position /= R.List_Style_Position;
         when Prop_White_Space => return L.White_Space /= R.White_Space;
         when Prop_Direction => return L.Direction /= R.Direction;
         when Prop_Unicode_Bidi => return L.Unicode_Bidi /= R.Unicode_Bidi;
         when Prop_Text_Overflow => return L.Text_Overflow /= R.Text_Overflow;
         when Prop_Text_Wrap_Mode =>
            return L.Text_Wrap_Mode /= R.Text_Wrap_Mode;
         when Prop_Line_Height => return L.Line_Height /= R.Line_Height;
         when Prop_Display => return L.Display /= R.Display;
         when Prop_Position => return L.Position /= R.Position;
         when Prop_Overflow =>
            --  Shorthand metadata; the two axes carry it.
            return False;
         when Prop_Overflow_X => return L.Overflow_X /= R.Overflow_X;
         when Prop_Overflow_Y => return L.Overflow_Y /= R.Overflow_Y;
         when Prop_Visibility => return L.Visibility /= R.Visibility;
         when Prop_Float => return L.Float_Mode /= R.Float_Mode;
         when Prop_Clear => return L.Clear_Mode /= R.Clear_Mode;
         when Prop_Content => return L.Content /= R.Content;
         when Prop_Mask_Image => return L.Mask_Image /= R.Mask_Image;
         when Prop_Mask_Size => return L.Mask_Size /= R.Mask_Size;
         when Prop_Mask_Position => return L.Mask_Position /= R.Mask_Position;
         when Prop_Top => return L.Top /= R.Top;
         when Prop_Right => return L.Right /= R.Right;
         when Prop_Bottom => return L.Bottom /= R.Bottom;
         when Prop_Left => return L.Left /= R.Left;
         when Prop_Opacity => return L.Opacity /= R.Opacity;
         when Prop_Transform => return L.Translation /= R.Translation;
         when Prop_Cursor => return L.Cursor /= R.Cursor;
         when Prop_Box_Shadow => return L.Box_Shadow /= R.Box_Shadow;
         when Prop_Object_Fit => return L.Object_Fit /= R.Object_Fit;
         when Prop_Object_Position =>
            return L.Object_Position /= R.Object_Position;
         when Prop_Flex_Direction =>
            return L.Flex_Direction /= R.Flex_Direction;
         when Prop_Flex_Wrap => return L.Flex_Wrap /= R.Flex_Wrap;
         when Prop_Justify_Content =>
            return L.Justify_Content /= R.Justify_Content;
         when Prop_Align_Items => return L.Align_Items /= R.Align_Items;
         when Prop_Align_Content => return L.Align_Content /= R.Align_Content;
         when Prop_Justify_Items => return L.Justify_Items /= R.Justify_Items;
         when Prop_Gap => return L.Gap /= R.Gap;
         when Prop_Grid_Columns =>
            return L.Grid_Columns /= R.Grid_Columns
              or else L.Column_Tracks /= R.Column_Tracks;
         when Prop_Grid_Rows =>
            return L.Grid_Rows /= R.Grid_Rows
              or else L.Row_Tracks /= R.Row_Tracks;
         when Prop_Grid_Template_Areas =>
            return L.Grid_Template_Areas /= R.Grid_Template_Areas;
         when Prop_Grid_Auto_Columns => return L.Auto_Columns /= R.Auto_Columns;
         when Prop_Grid_Auto_Rows => return L.Auto_Rows /= R.Auto_Rows;
         when Prop_Grid_Auto_Flow => return L.Grid_Auto_Flow /= R.Grid_Auto_Flow;
         when Prop_Align_Self => return L.Align_Self /= R.Align_Self;
         when Prop_Justify_Self => return L.Justify_Self /= R.Justify_Self;
         when Prop_Flex_Grow => return L.Flex_Grow /= R.Flex_Grow;
         when Prop_Flex_Shrink => return L.Flex_Shrink /= R.Flex_Shrink;
         when Prop_Flex_Basis => return L.Flex_Basis /= R.Flex_Basis;
         when Prop_Order => return L.Order /= R.Order;
         when Prop_Grid_Column => return L.Grid_Column /= R.Grid_Column;
         when Prop_Grid_Row => return L.Grid_Row /= R.Grid_Row;
         when Prop_Grid_Column_Span =>
            return L.Grid_Column_Span /= R.Grid_Column_Span;
         when Prop_Grid_Row_Span => return L.Grid_Row_Span /= R.Grid_Row_Span;
         when Prop_Grid_Area => return L.Grid_Lines /= R.Grid_Lines;
         when Prop_Fill => return L.Fill /= R.Fill;
         when Prop_Stroke => return L.Stroke /= R.Stroke;
         when Prop_Stroke_Width => return L.Stroke_Width /= R.Stroke_Width;
         when Prop_Fill_Opacity => return L.Fill_Opacity /= R.Fill_Opacity;
         when Prop_Stroke_Opacity => return L.Stroke_Opacity /= R.Stroke_Opacity;
         when Prop_Fill_Rule => return L.Fill_Rule /= R.Fill_Rule;
         when Prop_Stroke_Linecap => return L.Stroke_Linecap /= R.Stroke_Linecap;
         when Prop_Stroke_Linejoin => return L.Stroke_Linejoin /= R.Stroke_Linejoin;
         when Prop_Stroke_Dasharray => return L.Stroke_Dasharray /= R.Stroke_Dasharray;
         when Prop_Stroke_Dashoffset => return L.Stroke_Dashoffset /= R.Stroke_Dashoffset;
         when Prop_Stroke_Miterlimit => return L.Stroke_Miterlimit /= R.Stroke_Miterlimit;
         when Prop_Border_Collapse => return L.Border_Collapse /= R.Border_Collapse;
         when Prop_Border_Spacing => return L.Border_Spacing /= R.Border_Spacing;
         when Prop_Caption_Side => return L.Caption_Side /= R.Caption_Side;
         when Prop_Overflow_Wrap => return L.Overflow_Wrap /= R.Overflow_Wrap;
         when Prop_Z_Index => return L.Z_Index /= R.Z_Index;
         when Prop_Transition => return L.Transition /= R.Transition;
      end case;
   end Property_Differs;

   -------------------------------------------------
   -- Normalize_Color
   -------------------------------------------------

   procedure Normalize_Color (C : Color_Value;
                              R, G, B : out Natural;
                              A : out Float)
   is
      function Channel (V : Natural) return Natural is (Natural'Min (V, 255));
      --  NaN fails both tests and reads as 0 (CSS Values 4 §10.9).
      function Unit (V : Float) return Float is
        (if V >= 1.0 then 1.0 elsif V >= 0.0 then V else 0.0);
   begin
      case C.Kind is
         when Named =>
            R := Named_Color_RGB (C.Name).R;
            G := Named_Color_RGB (C.Name).G;
            B := Named_Color_RGB (C.Name).B;
            A := (if C.Name = Transparent then 0.0 else 1.0);
         when RGB =>
            R := Channel (C.R); G := Channel (C.G); B := Channel (C.B);
            A := 1.0;
         when RGBA =>
            R := Channel (C.RA); G := Channel (C.GA); B := Channel (C.BA);
            A := Unit (C.Alpha);
      end case;
   end Normalize_Color;

   -------------------------------------------------
   -- Value_Hash
   -------------------------------------------------

   package body Value_Hash is

      --  A calc() length in an arena digests its id: Num would fold the
      --  ids' Floats into a handful of keys. Out of line, so a length in
      --  another unit pays one comparison.
      function Add_Calc (H : Digest; L : Length_Value) return Digest
      with No_Inline;

      function Add_Calc (H : Digest; L : Length_Value) return Digest is
        (Mix (Mix (H, (if L.Amount < 0.0 then Digest (Local_Calc_Id (L))
                       else Num (L.Amount))),
              CSS_Unit'Pos (L.Unit)));

      function Add (H : Digest; L : Length_Value) return Digest is
        (if L.Unit = Calc then Add_Calc (H, L)
         else Mix (Mix (H, Num (L.Amount)), CSS_Unit'Pos (L.Unit)));

      function Add (H : Digest; C : Color_Value) return Digest is
        (case C.Kind is
            when Named => Mix (Mix (H, 1), Named_Color'Pos (C.Name)),
            when RGB   => Mix (Mix (Mix (Mix (H, 2), Digest (C.R)),
                                    Digest (C.G)), Digest (C.B)),
            when RGBA  => Mix (Mix (Mix (Mix (Mix (H, 3), Digest (C.RA)),
                                         Digest (C.GA)), Digest (C.BA)),
                               Num (C.Alpha)));

      function Add (H : Digest; S : Size_Value) return Digest is
        (case S.Kind is
            when Fixed  => Add (Mix (H, Size_Kind'Pos (S.Kind)), S.Size),
            when others => Mix (H, Size_Kind'Pos (S.Kind)));

      function Add (H : Digest; I : Inset_Value) return Digest is
        (case I.Kind is
            when Fixed => Add (Mix (H, 7), I.Length),
            when Auto  => Mix (H, 8));

      function Add (H : Digest; M : Margin_Value) return Digest is
        (case M.Kind is
            when Fixed => Add (Mix (H, 9), M.Length),
            when Auto  => Mix (H, 10));

      function Add (H : Digest; B : CSS_Box_Value) return Digest is
        (case B.Kind is
            when Gap_Uniform => Add (Mix (H, 11), B.All_Sides),
            when Axis        => Add (Add (Mix (H, 12), B.Vertical),
                                     B.Horizontal),
            when Per_Side    =>
              Add (Add (Add (Add (Mix (H, 13), B.Sides (Top)),
                             B.Sides (Right)),
                        B.Sides (Bottom)), B.Sides (Left)));

      function Add (H : Digest; W : Border_Width_Value) return Digest is
        (case W.Kind is
            when Gap_Uniform => Add (Mix (H, 14), W.All_Edges),
            when Per_Edge    =>
              Add (Add (Add (Add (Mix (H, 15), W.Edges (Top)),
                             W.Edges (Right)),
                        W.Edges (Bottom)), W.Edges (Left)));

      function Add (H : Digest; C : Border_Color_Value) return Digest is
        (case C.Kind is
            when Gap_Uniform => Add (Mix (H, 16), C.All_Edges),
            when Per_Edge    =>
              Add (Add (Add (Add (Mix (H, 17), C.Edges (Top)),
                             C.Edges (Right)),
                        C.Edges (Bottom)), C.Edges (Left)));

      function Add (H : Digest; R : Border_Radius_Value) return Digest is
        (case R.Kind is
            when Gap_Uniform => Add (Mix (H, 18), R.All_Corners),
            when Per_Corner  =>
              Add (Add (Add (Add (Mix (H, 19), R.Corners (Top_Left)),
                             R.Corners (Top_Right)),
                        R.Corners (Bottom_Right)), R.Corners (Bottom_Left)));

      function Add (H : Digest; S : Border_Style_Value) return Digest is
        (case S.Kind is
            when Gap_Uniform =>
              Mix (Mix (H, 20), Border_Style_Kind'Pos (S.All_Edges)),
            when Per_Edge    =>
              Mix (Mix (Mix (Mix (Mix (H, 21),
                                  Border_Style_Kind'Pos (S.Edges (Top))),
                             Border_Style_Kind'Pos (S.Edges (Right))),
                        Border_Style_Kind'Pos (S.Edges (Bottom))),
                   Border_Style_Kind'Pos (S.Edges (Left))));

      function Add (H : Digest; G : Gap_Value) return Digest is
        (case G.Kind is
            when Gap_Uniform  => Add (Mix (H, 22), G.All_Gap),
            when Gap_Separate =>
              Mix (Mix (Add (Add (Mix (H, 23), G.Row_Gap), G.Column_Gap),
                        Boolean'Pos (G.Has_Row)),
                   Boolean'Pos (G.Has_Column)));

      function Add (H : Digest; L : Line_Height_Value) return Digest is
        (case L.Kind is
            when LH_Normal => Mix (H, 24),
            when LH_Number => Mix (Mix (H, 25), Num (L.Multiplier)),
            when LH_Length => Add (Mix (H, 26), L.Height));

      function Add (H : Digest; F : Flex_Basis_Value) return Digest is
        (case F.Kind is
            when Fixed  => Add (Mix (H, 27), F.Size),
            when others => Mix (Mix (H, 28), Flex_Basis_Kind'Pos (F.Kind)));

      function Add (H : Digest; S : Box_Shadow_Value) return Digest is
        (Add (Add (Add (Add (Add (Mix (H, 29), S.Offset_X), S.Offset_Y),
                        S.Blur_Radius), S.Spread_Radius), S.Color));

      function Add (H : Digest; P : Object_Position_Value) return Digest is
        (case P.Kind is
            when Keyword_Pos =>
              Mix (Mix (Mix (H, 30),
                        Object_Position_Keyword'Pos (P.H_Keyword)),
                   Object_Position_Keyword'Pos (P.V_Keyword)),
            when Length_Pos  =>
              Add (Add (Mix (H, 31), P.X_Offset), P.Y_Offset));

      function Add (H : Digest; T : Transition_Spec) return Digest is
         Result : Digest := Mix (Mix (H, Num (T.Duration)),
                                 Easing_Kind'Pos (T.Easing));
      begin
         for P in Animatable_Property loop
            Result := Mix (Result, Boolean'Pos (T.Properties (P)));
         end loop;
         return Result;
      end Add;

      --  A picture reaches the digest as its kind and whether it names a
      --  live image, the two things Image_Handle answers from outside
      --  Adi.Image. A gradient reaches it as its handle, which
      --  Shared_Gradient has already made canonical.
      function Add (H : Digest; B : Background_Image_Value) return Digest is
        (case B.Kind is
            when No_Image      => Mix (H, 32),
            when Picture_Image =>
              Mix (Mix (H, 33), Boolean'Pos (Adi.Image.Is_Valid (B.Image))),
            when Url_Image     => Mix (Mix (H, 34), Digest (B.URI)),
            when Linear_Gradient_Image =>
              (if B.Gradient = No_Gradient then Mix (H, 35)
               else Mix (Mix (H, 36), Digest (Gradient_Number (B.Gradient)))),
            when Layered_Images => Mix (Mix (H, 46), Digest (B.Layers)));

      function Add (H : Digest; F : Font_Family_Value) return Digest is
        (case F.Kind is
            when By_Handle => Mix (Mix (H, 37), Digest (F.Handle)),
            when By_Name   => Mix (Mix (H, 38), Digest (F.Name)));

      function Add (H : Digest; L : List_Style_Type_Value) return Digest is
        (case L.Kind is
            when List_Style_Custom_String =>
              Mix (Mix (H, 39), Digest (L.Marker)),
            when others =>
              Mix (Mix (H, 40), List_Style_Type_Kind'Pos (L.Kind)));

      function Add (H : Digest; C : Content_Value) return Digest is
        (Mix (Mix (Mix (H, 41), Content_Kind'Pos (C.Kind)), Digest (C.Text)));

      function Add (H : Digest; M : Mask_Size_Value) return Digest is
        (Mix (Mix (Mix (Add (Add (Mix (H, 42), M.Width), M.Height),
                        Mask_Size_Kind'Pos (M.Kind)),
                   Boolean'Pos (M.Auto_Width)),
              Boolean'Pos (M.Auto_Height)));

      function Add (H : Digest; L : List_Style_Image_Value) return Digest is
        (case L.Kind is
            when List_Image_URL  => Mix (Mix (H, 41), Digest (L.URI)),
            when List_Image_None => Mix (H, 42));

      function Add (H : Digest; T : Track_Min) return Digest is
        (case T.Kind is
            when By_Length                 => Add (H, T.Length),
            when By_Auto .. By_Max_Content => Mix (H, Track_Size_Kind'Pos (T.Kind)));

      function Add (H : Digest; T : Track_Max) return Digest is
        (case T.Kind is
            when By_Length                 => Add (H, T.Length),
            when By_Flex                   => Mix (Mix (H, 43), Num (T.Factor)),
            when By_Auto .. By_Max_Content => Mix (H, Track_Size_Kind'Pos (T.Kind)));

      function Add (H : Digest; T : Grid_Track) return Digest is
        (case T.Form is
            when Track_Minmax      => Add (Add (Mix (H, 44), T.Min), T.Max),
            when Track_Fit_Content => Add (Mix (H, 45), T.Limit));

      function Add (H : Digest; G : Grid_Track_List) return Digest is
         Result : Digest := Mix (Mix (H, Digest (G.Count)), Digest (G.Names.Names));
      begin
         if G.Repeat.Kind /= No_Auto_Repeat then
            Result := Mix (Mix (Mix (Mix (Result, Auto_Repeat_Kind'Pos (G.Repeat.Kind)),
                                     Digest (G.Repeat.First)),
                                Digest (G.Repeat.Last)),
                           Digest (G.Repeat.Names.Names));
         end if;
         for T of G.Tracks (1 .. G.Count) loop
            Result := Add (Result, T);
         end loop;
         return Result;
      end Add;

      function Add (H : Digest; L : Grid_Line_Value) return Digest is
        (Mix (Mix (Mix (H, Digest'Mod (L.Number)), Digest (L.Name)),
              Boolean'Pos (L.Span)));

      function Add (H : Digest; L : Grid_Line_Set) return Digest is
         Result : Digest := H;
      begin
         for E in Grid_Line_Edge loop
            Result := Add (Mix (Result, Grid_Line_State'Pos (L (E).State)),
                           L (E).Line);
         end loop;
         return Result;
      end Add;

      function Add (H : Digest; P : Paint_Value) return Digest is
        (case P.Kind is
            when Paint_Color => Add (Mix (H, 43), P.Color),
            when Paint_URL   =>
              Add (Mix (Mix (Mix (H, 44), Digest (P.Reference)),
                        Paint_Fallback'Pos (P.Fallback)),
                   P.Fallback_Color),
            when others      => Mix (H, 45 + Paint_Kind'Pos (P.Kind)));

   end Value_Hash;

   use Value_Hash;

   -------------------------------------------------
   -- Value stores
   -------------------------------------------------

   --  A value store's containers, read for Store_Statistics.Held_Bytes.
   type Store_Shape is record
      Value_Size, Index_Size          : Natural := 0;
      Capacity, Buckets, Slots, Count : Ada.Containers.Count_Type := 0;
   end record;

   --  One store per value type wide enough to want one. Interning is by
   --  value, so RGBA (0, 0, 0, 0.25) named in six rules is one entry,
   --  and a store never releases: the vocabulary a program names is
   --  what bounds it. A Store is one type's entries; the global stores
   --  are one set of them, each value arena another (Store_Set).
   generic
      Name : Stats.Value_Store_Name;
      type Value_Type is private;
      with function Digest (H : Value_Hash.Digest; V : Value_Type)
        return Value_Hash.Digest;
      --  What a reference into a released arena reads as.
      None : Value_Type;
      --  Instantiated outside: an instance inside the generic's spec
      --  would size its element on the stack dynamically.
      with package Value_Vectors is new Ada.Containers.Vectors
        (Index_Type => Positive, Element_Type => Value_Type, others => <>);
   package Value_Store is
      type Store is limited private;
      --  V's index in S, added when S does not hold it. Arena is the
      --  set S is in, which the trace names an entry by.
      function Intern
        (S : in out Store; V : Value_Type; Arena : Value_Arena) return Positive;
      --  As Intern, S being open arena Arena's: a new entry is charged to
      --  its budget (Arenas.Take), and zero answers one refused. V is
      --  digested once.
      function Intern_Charged (S : in out Store; V : Value_Type; Arena : Arena_Number)
        return Natural;
      --  The index V is held at, zero if it is not.
      function Find (S : Store; V : Value_Type) return Natural;
      --  Tells the trace of an intern answered without Intern: V found
      --  held at Index, or refused, Index zero.
      procedure Trace (V : Value_Type; Index : Natural);
      function Get (S : Store; I : Positive) return Value_Type;
      --  The value at I: past what S holds, None for a local reference
      --  (Local) and Constraint_Error for a global one, as Get raises.
      function Get_At (S : Store; I : Natural; Local : Boolean) return Value_Type;
      function Count (S : Store) return Natural;
      function Bytes (S : Store) return Natural;
      function Shape (S : Store) return Store_Shape;
      --  What an entry costs an arena: the value and the heap it takes
      --  besides (Arenas.Entry_Overhead).
      function Entry_Cost return Natural is
        (Value_Type'Max_Size_In_Storage_Elements + Arenas.Entry_Overhead);
   private
      package Index_Vectors is new Ada.Containers.Vectors
     (Positive, Positive);

      function Same_Hash (H : Ada.Containers.Hash_Type)
        return Ada.Containers.Hash_Type is (H);

      --  Indexes grouped by digest, so interning probes a handful of
      --  candidates rather than the whole store.
      package Index_Maps is new Ada.Containers.Hashed_Maps
        (Key_Type        => Ada.Containers.Hash_Type,
         Element_Type    => Index_Vectors.Vector,
         Hash            => Same_Hash,
         Equivalent_Keys => Ada.Containers."=",
         "="             => Index_Vectors."=");

      type Store is limited record
         Values    : Value_Vectors.Vector;
         By_Digest : Index_Maps.Map;
      end record;
   end Value_Store;

   package body Value_Store is

      function Count (S : Store) return Natural is (Natural (S.Values.Length));

      function Bytes (S : Store) return Natural is
        (Count (S) * Value_Type'Max_Size_In_Storage_Elements);

      function Shape (S : Store) return Store_Shape is
        ((Value_Size => Value_Type'Max_Size_In_Storage_Elements,
          Index_Size => Index_Vectors.Vector'Max_Size_In_Storage_Elements,
          Capacity   => S.Values.Capacity,
          Buckets    => S.By_Digest.Length,
          Slots      => S.By_Digest.Capacity,
          Count      => S.Values.Length));

      function Get (S : Store; I : Positive) return Value_Type is
        (S.Values.Element (I));

      function Get_At (S : Store; I : Natural; Local : Boolean) return Value_Type is
        (if I in 1 .. S.Values.Last_Index then S.Values.Element (I)
         elsif Local then None
         else raise Constraint_Error with "a reference past its store");

      function Find (S : Store; V : Value_Type) return Natural is
         Bucket : constant Index_Maps.Cursor :=
           S.By_Digest.Find (Digest (Value_Hash.Seed, V));
      begin
         if Index_Maps.Has_Element (Bucket) then
            for I of Index_Maps.Element (Bucket) loop
               if S.Values.Element (I) = V then
                  return I;
               end if;
            end loop;
         end if;
         return 0;
      end Find;

      procedure Report (Key : Ada.Containers.Hash_Type; Index : Natural)
        with Inline is
      begin
         if Adi.Build_Profile.Is_Development
           and then Adi.Intern_Trace.Current /= null
         then
            Adi.CSS_Styles.Trace (Stats.Store_Key (Name), Key, Index);
         end if;
      end Report;

      procedure Trace (V : Value_Type; Index : Natural) is
      begin
         if Adi.Build_Profile.Is_Development
           and then Adi.Intern_Trace.Current /= null
         then
            Report (Digest (Value_Hash.Seed, V), Index);
         end if;
      end Trace;

      function Intern
        (S : in out Store; V : Value_Type; Arena : Value_Arena) return Positive
      is
         Key    : constant Ada.Containers.Hash_Type :=
           Digest (Value_Hash.Seed, V);
         Bucket : constant Index_Maps.Cursor := S.By_Digest.Find (Key);

         function Named (I : Positive) return Natural is
           (if Arena in Arena_Number then Arenas.Local_Id (Arena, I) else I);
      begin
         if Index_Maps.Has_Element (Bucket) then
            for I of Index_Maps.Element (Bucket) loop
               if S.Values.Element (I) = V then
                  Report (Key, Named (I));
                  return I;
               end if;
            end loop;
         end if;

         S.Values.Append (V);

         declare
            Fresh_Index : constant Positive := Positive (S.Values.Length);
         begin
            if Index_Maps.Has_Element (Bucket) then
               S.By_Digest.Reference (Bucket).Append (Fresh_Index);
            else
               declare
                  Fresh : Index_Vectors.Vector;
               begin
                  Fresh.Append (Fresh_Index);
                  S.By_Digest.Insert (Key, Fresh);
               end;
            end if;
            Report (Key, Named (Fresh_Index));
            return Fresh_Index;
         end;
      end Intern;

      function Intern_Charged (S : in out Store; V : Value_Type; Arena : Arena_Number)
        return Natural
      is
         Key    : constant Ada.Containers.Hash_Type :=
           Digest (Value_Hash.Seed, V);
         Bucket : constant Index_Maps.Cursor := S.By_Digest.Find (Key);
      begin
         if Index_Maps.Has_Element (Bucket) then
            for I of Index_Maps.Element (Bucket) loop
               if S.Values.Element (I) = V then
                  Report (Key, Arenas.Local_Id (Arena, I));
                  return I;
               end if;
            end loop;
         end if;

         if not Arenas.Take (Arena, Count (S), Entry_Cost) then
            Report (Key, 0);
            return 0;
         end if;
         S.Values.Append (V);

         declare
            Fresh_Index : constant Positive := Positive (S.Values.Length);
         begin
            if Index_Maps.Has_Element (Bucket) then
               S.By_Digest.Reference (Bucket).Append (Fresh_Index);
            else
               declare
                  Fresh : Index_Vectors.Vector;
               begin
                  Fresh.Append (Fresh_Index);
                  S.By_Digest.Insert (Key, Fresh);
               end;
            end if;
            Report (Key, Arenas.Local_Id (Arena, Fresh_Index));
            return Fresh_Index;
         end;
      end Intern_Charged;

   end Value_Store;

   function Float_Digest (H : Value_Hash.Digest; V : Float)
     return Value_Hash.Digest is (Value_Hash.Mix (H, Value_Hash.Num (V)));

   package Color_Vectors is new Ada.Containers.Vectors
     (Positive, Color_Value);
   package Color_Values is new Value_Store
     (Color_Store, Color_Value, Value_Hash.Add,
      C (Transparent), Color_Vectors);
   package Length_Vectors is new Ada.Containers.Vectors
     (Positive, Length_Value);
   package Length_Values is new Value_Store
     (Length_Store, Length_Value, Value_Hash.Add, Zero_Length, Length_Vectors);
   package Size_Vectors is new Ada.Containers.Vectors
     (Positive, Size_Value);
   package Size_Values is new Value_Store
     (Size_Store, Size_Value, Value_Hash.Add, Default_Size, Size_Vectors);
   package Box_Vectors is new Ada.Containers.Vectors
     (Positive, CSS_Box_Value);
   package Box_Values is new Value_Store
     (Box_Store, CSS_Box_Value, Value_Hash.Add, Default_CSS_Box, Box_Vectors);
   package Border_Width_Vectors is new Ada.Containers.Vectors
     (Positive, Border_Width_Value);
   package Border_Width_Values is new Value_Store
     (Border_Width_Store, Border_Width_Value, Value_Hash.Add,
      Default_Border_Width, Border_Width_Vectors);
   package Border_Color_Vectors is new Ada.Containers.Vectors
     (Positive, Border_Color_Value);
   package Border_Color_Values is new Value_Store
     (Border_Color_Store, Border_Color_Value, Value_Hash.Add,
      Default_Border_Color_Val, Border_Color_Vectors);
   package Border_Style_Vectors is new Ada.Containers.Vectors
     (Positive, Border_Style_Value);
   package Border_Style_Values is new Value_Store
     (Border_Style_Store, Border_Style_Value, Value_Hash.Add,
      Default_Border_Style, Border_Style_Vectors);
   package Border_Radius_Vectors is new Ada.Containers.Vectors
     (Positive, Border_Radius_Value);
   package Border_Radius_Values is new Value_Store
     (Border_Radius_Store, Border_Radius_Value, Value_Hash.Add,
      Default_Radius, Border_Radius_Vectors);
   package Gap_Vectors is new Ada.Containers.Vectors
     (Positive, Gap_Value);
   package Gap_Values is new Value_Store
     (Gap_Store, Gap_Value, Value_Hash.Add, Default_Gap, Gap_Vectors);
   package Shadow_Vectors is new Ada.Containers.Vectors
     (Positive, Box_Shadow_Value);
   package Shadow_Values is new Value_Store
     (Shadow_Store, Box_Shadow_Value, Value_Hash.Add,
      No_Shadow, Shadow_Vectors);
   package Transition_Vectors is new Ada.Containers.Vectors
     (Positive, Transition_Spec);
   package Transition_Values is new Value_Store
     (Transition_Store, Transition_Spec, Value_Hash.Add,
      Default_Transition, Transition_Vectors);
   package Float_Vectors is new Ada.Containers.Vectors
     (Positive, Float);
   package Float_Kinds is new Value_Store
     (Float_Store, Float, Float_Digest, 0.0, Float_Vectors);

   package Inset_Vectors is new Ada.Containers.Vectors
     (Positive, Inset_Value);
   package Inset_Values is new Value_Store
     (Inset_Store, Inset_Value, Value_Hash.Add, Default_Inset, Inset_Vectors);
   package Line_Height_Vectors is new Ada.Containers.Vectors
     (Positive, Line_Height_Value);
   package Line_Height_Values is new Value_Store
     (Line_Height_Store, Line_Height_Value, Value_Hash.Add,
      Default_Line_Height, Line_Height_Vectors);
   package Flex_Basis_Vectors is new Ada.Containers.Vectors
     (Positive, Flex_Basis_Value);
   package Flex_Basis_Values is new Value_Store
     (Flex_Basis_Store, Flex_Basis_Value, Value_Hash.Add,
      Default_Flex_Basis, Flex_Basis_Vectors);
   package Object_Position_Vectors is new Ada.Containers.Vectors
     (Positive, Object_Position_Value);
   package Object_Position_Values is new Value_Store
     (Object_Position_Store, Object_Position_Value, Value_Hash.Add,
      Default_Object_Position, Object_Position_Vectors);
   package Bg_Image_Vectors is new Ada.Containers.Vectors
     (Positive, Background_Image_Value);
   package Bg_Image_Values is new Value_Store
     (Background_Image_Store, Background_Image_Value, Value_Hash.Add,
      Default_Background_Image, Bg_Image_Vectors);
   package Font_Family_Vectors is new Ada.Containers.Vectors
     (Positive, Font_Family_Value);
   package Font_Family_Values is new Value_Store
     (Font_Family_Store, Font_Family_Value, Value_Hash.Add,
      Default_Font_Family, Font_Family_Vectors);
   package List_Type_Vectors is new Ada.Containers.Vectors
     (Positive, List_Style_Type_Value);
   package List_Type_Values is new Value_Store
     (List_Style_Type_Store, List_Style_Type_Value, Value_Hash.Add,
      Default_List_Style_Type, List_Type_Vectors);
   package List_Image_Vectors is new Ada.Containers.Vectors
     (Positive, List_Style_Image_Value);
   package List_Image_Values is new Value_Store
     (List_Style_Image_Store, List_Style_Image_Value, Value_Hash.Add,
      No_List_Image, List_Image_Vectors);
   package Content_Vectors is new Ada.Containers.Vectors
     (Positive, Content_Value);
   package Content_Values is new Value_Store
     (Content_Store, Content_Value, Value_Hash.Add,
      Default_Content, Content_Vectors);
   package Mask_Size_Vectors is new Ada.Containers.Vectors
     (Positive, Mask_Size_Value);
   package Mask_Size_Values is new Value_Store
     (Mask_Size_Store, Mask_Size_Value, Value_Hash.Add,
      Default_Mask_Size, Mask_Size_Vectors);

   --  An order is the one signed value a rule holds, so the reference
   --  carries the non-negative ones outright and the store answers for
   --  the rest.
   function Order_Digest (H : Value_Hash.Digest; V : Order_Value)
     return Value_Hash.Digest is
     (Value_Hash.Mix (H, Value_Hash.Digest (Integer (V) mod 2 ** 24)));

   package Order_Vectors is new Ada.Containers.Vectors
     (Positive, Order_Value);
   package Order_Values is new Value_Store
     (Order_Store, Order_Value, Order_Digest, Default_Order, Order_Vectors);

   --  The z-index levels the reference cannot carry: negative ones and
   --  Integer'Last.
   function Z_Index_Digest (H : Value_Hash.Digest; V : Z_Index_Value)
     return Value_Hash.Digest is
     (Value_Hash.Mix (H, Value_Hash.Digest (Integer (V) mod 2 ** 24)));

   package Z_Index_Vectors is new Ada.Containers.Vectors
     (Positive, Z_Index_Value);
   package Z_Index_Values is new Value_Store
     (Z_Index_Store, Z_Index_Value, Z_Index_Digest,
      Default_Z_Index, Z_Index_Vectors);

   --  One margin side, which a rule set names through a slot and a chain
   --  step never does.
   package Margin_Vectors is new Ada.Containers.Vectors
     (Positive, Margin_Value);
   package Margin_Values is new Value_Store
     (Margin_Store, Margin_Value, Value_Hash.Add, Zero_Margin, Margin_Vectors);
   --  Grid_Tracks_Id N is entry N; No_Grid_Tracks has none.
   package Track_Vectors is new Ada.Containers.Vectors
     (Positive, Grid_Track_List);
   package Track_Values is new Value_Store
     (Grid_Track_Store, Grid_Track_List, Value_Hash.Add,
      Default_Grid_Track_List, Track_Vectors);
   package Grid_Line_Vectors is new Ada.Containers.Vectors
     (Positive, Grid_Line_Value);
   package Grid_Line_Values is new Value_Store
     (Grid_Line_Store, Grid_Line_Value, Value_Hash.Add,
      Auto_Grid_Line, Grid_Line_Vectors);

   --  Grid_Lines_Id N is entry N; No_Grid_Lines, Unnamed_Lines, has none.
   package Line_Set_Vectors is new Ada.Containers.Vectors
     (Positive, Grid_Line_Set);
   package Line_Set_Values is new Value_Store
     (Grid_Line_Set_Store, Grid_Line_Set, Value_Hash.Add,
      Unnamed_Lines, Line_Set_Vectors);

   --  A layer, or a set of geometry longhands: Background_Layers_Id and
   --  Background_Geometry_Id N are entry N.
   type Background_Entry (Is_Geometry : Boolean := False) is record
      case Is_Geometry is
         when False => Layer    : Background_Layer;
         when True  => Geometry : Background_Geometry;
      end case;
   end record;

   function Background_Digest (H : Value_Hash.Digest; V : Background_Entry)
     return Value_Hash.Digest is
     (case V.Is_Geometry is
         when False =>
           Mix (Mix (Mix (Add (Add (Add (H, V.Layer.Image), V.Layer.Position), V.Layer.Size),
                          Boolean'Pos (V.Layer.Repeat_X)),
                     Boolean'Pos (V.Layer.Repeat_Y)),
                Digest (V.Layer.Next)),
         when True =>
           [for L of V.Geometry => Digest (L)]'Reduce (Mix, H));

   package Background_Vectors is new Ada.Containers.Vectors
     (Positive, Background_Entry);
   package Background_Values is new Value_Store
     (Background_Layer_Store, Background_Entry, Background_Digest,
      (Is_Geometry => False, Layer => (others => <>)), Background_Vectors);

   function Decoration_Digest (H : Value_Hash.Digest; V : Decoration_Value)
     return Value_Hash.Digest is
     (Mix (Add (Add (Mix (Mix (Add (Add (H, V.Color), V.Used_Color),
                              Text_Decoration_Value'Pos (V.Line)),
                         Text_Decoration_Style_Value'Pos (V.Style)),
                    (if V.Thickness.Kind = Thickness_Length then V.Thickness.Length
                     else Zero_Length)),
               V.Font_Size),
           Value_Hash.Digest (Natural (V.Above) mod 2 ** 24)));

   package Decoration_Vectors is new Ada.Containers.Vectors
     (Positive, Decoration_Value);
   package Decoration_Values is new Value_Store
     (Decoration_Store, Decoration_Value, Decoration_Digest, (others => <>), Decoration_Vectors);

   --  A Paint_Id is the store index less one, so the four constants
   --  name the four entries interned first, below.
   package Paint_Vectors is new Ada.Containers.Vectors
     (Positive, Paint_Value);
   package Paint_Values is new Value_Store
     (Paint_Store, Paint_Value, Value_Hash.Add,
      (Kind => Paint_None), Paint_Vectors);

   -------------------------------------------------
   -- Dash-array stores
   -------------------------------------------------

   --  One length blob and one span per list, grouped by digest like a
   --  value store. Index N is span N; No_Dashes, the empty list, has none.
   type Dash_Span is record
      First : Positive := 1;
      Count : Natural  := 0;
   end record;

   package Dash_Length_Vectors is new Ada.Containers.Vectors
     (Positive, Length_Value);
   package Dash_Span_Vectors is new Ada.Containers.Vectors
     (Positive, Dash_Span);
   package Dash_Id_Vectors is new Ada.Containers.Vectors
     (Positive, Dash_Array_Id);

   function Dash_Digest (H : Ada.Containers.Hash_Type)
     return Ada.Containers.Hash_Type is (H);

   package Dash_Index_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Ada.Containers.Hash_Type,
      Element_Type    => Dash_Id_Vectors.Vector,
      Hash            => Dash_Digest,
      Equivalent_Keys => Ada.Containers."=",
      "="             => Dash_Id_Vectors."=");

   type Dash_Store is limited record
      Lengths : Dash_Length_Vectors.Vector;
      Spans   : Dash_Span_Vectors.Vector;
      Index   : Dash_Index_Maps.Map;
   end record;

   -------------------------------------------------
   -- Store sets and arenas
   -------------------------------------------------

   --  Every store a reference or an id can name: the global set, and
   --  one per open arena that has interned something.
   type Store_Set is limited record
      Colors          : aliased Color_Values.Store;
      Lengths         : aliased Length_Values.Store;
      Sizes           : aliased Size_Values.Store;
      Boxes           : aliased Box_Values.Store;
      Border_Widths   : aliased Border_Width_Values.Store;
      Border_Colors   : aliased Border_Color_Values.Store;
      Border_Styles   : aliased Border_Style_Values.Store;
      Border_Radii    : aliased Border_Radius_Values.Store;
      Gaps            : aliased Gap_Values.Store;
      Shadows         : aliased Shadow_Values.Store;
      Transitions     : aliased Transition_Values.Store;
      Floats          : aliased Float_Kinds.Store;
      Insets          : aliased Inset_Values.Store;
      Line_Heights    : aliased Line_Height_Values.Store;
      Flex_Bases      : aliased Flex_Basis_Values.Store;
      Positions       : aliased Object_Position_Values.Store;
      Bg_Images       : aliased Bg_Image_Values.Store;
      Font_Families   : aliased Font_Family_Values.Store;
      List_Types      : aliased List_Type_Values.Store;
      List_Images     : aliased List_Image_Values.Store;
      Contents        : aliased Content_Values.Store;
      Mask_Sizes      : aliased Mask_Size_Values.Store;
      Orders          : aliased Order_Values.Store;
      Z_Indexes       : aliased Z_Index_Values.Store;
      Margins         : aliased Margin_Values.Store;
      Tracks          : aliased Track_Values.Store;
      Grid_Lines      : aliased Grid_Line_Values.Store;
      Line_Sets       : aliased Line_Set_Values.Store;
      Backgrounds     : aliased Background_Values.Store;
      Decorations     : aliased Decoration_Values.Store;
      Paints          : aliased Paint_Values.Store;
      Texts           : Text_Store;
      Gradients       : Gradient_Store;
      Dashes          : Dash_Store;
   end record;

   type Store_Set_Access is access all Store_Set;

   Global     : aliased Store_Set;
   Global_Set : constant not null Store_Set_Access := Global'Access;

   --  The arenas' sets by number, null where an arena holds none.
   Arena_Sets : array (Arena_Number) of Store_Set_Access;

   --  The set A names: the global one, an open arena's, or null.
   function Set_Of (A : Value_Arena) return Store_Set_Access is
     (if A in Arena_Number then Arena_Sets (A) else Global_Set);

   procedure Free is new Ada.Unchecked_Deallocation (Store_Set, Store_Set_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Linear_Gradient_Value, Linear_Gradient_Ref);

   --  The set a writer interns into in arena A, made the first time; null
   --  for an arena not open.
   function Set_For (A : Arena_Number) return Store_Set_Access is
   begin
      if Arena_Sets (A) = null and then Arenas.Is_Open (A) then
         Arena_Sets (A) := new Store_Set;
      end if;
      return Arena_Sets (A);
   end Set_For;

   --  The set a writer told A interns into: the global one, an open
   --  arena's (made the first time), or null.
   function Write_Set (A : Value_Arena) return Store_Set_Access is
     (if A in Arena_Number then Set_For (A) else Global_Set);

   --  Arena A's set freed as it is released (Arenas' release hook). The
   --  number is free already, so whatever freeing the set meets -- a
   --  container a failure left busy -- what named it reads as none.
   procedure Drop_Set (A : Arena_Number) is
      Set : Store_Set_Access := Arena_Sets (A);
   begin
      Arena_Sets (A) := null;
      if Set /= null then
         for I in 1 .. Set.Gradients.Refs.Last_Index loop
            declare
               G : Linear_Gradient_Ref := Set.Gradients.Refs.Element (I);
            begin
               Free (G);
            end;
         end loop;
         Free (Set);
      end if;
   exception
      when others =>
         null;
   end Drop_Set;

   --  Where a value goes: the arena a part of it lives in, which it may
   --  not leave, or else where the writer was told.
   function Place (Home, Into : Value_Arena) return Value_Arena is
     (if Home /= Global_Values then Home else Arenas.Destination (Into))
   with Inline;

   function Either (A, B : Value_Arena) return Value_Arena is
     (if A /= Global_Values then A else B);

   --  The arena of the parts a value names (Global_Values for none).
   generic
      type T is private;
   function Nowhere (V : T) return Value_Arena;

   function Nowhere (V : T) return Value_Arena is
      pragma Unreferenced (V);
   begin
      return Global_Values;
   end Nowhere;

   function Home is new Nowhere (Color_Value);
   function Home (L : Length_Value) return Value_Arena is
     (if L.Unit /= Calc or else not (L.Amount < 0.0) then Global_Values
      else Arenas.Arena_Of_Id (Local_Calc_Id (L)));
   function Home (V : Size_Value) return Value_Arena is
     (if V.Kind = Fixed then Home (V.Size) else Global_Values);
   function Home (V : CSS_Box_Value) return Value_Arena is
     (case V.Kind is
         when Gap_Uniform => Home (V.All_Sides),
         when Axis        => Either (Home (V.Vertical), Home (V.Horizontal)),
         when Per_Side    =>
           Either (Either (Home (V.Sides (Top)), Home (V.Sides (Right))),
                   Either (Home (V.Sides (Bottom)), Home (V.Sides (Left)))));
   function Home (V : Border_Width_Value) return Value_Arena is
     (case V.Kind is
         when Gap_Uniform => Home (V.All_Edges),
         when Per_Edge    =>
           Either (Either (Home (V.Edges (Top)), Home (V.Edges (Right))),
                   Either (Home (V.Edges (Bottom)), Home (V.Edges (Left)))));
   function Home is new Nowhere (Border_Color_Value);
   function Home is new Nowhere (Border_Style_Value);
   function Home (V : Border_Radius_Value) return Value_Arena is
     (case V.Kind is
         when Gap_Uniform => Home (V.All_Corners),
         when Per_Corner  =>
           Either (Either (Home (V.Corners (Top_Left)), Home (V.Corners (Top_Right))),
                   Either (Home (V.Corners (Bottom_Right)),
                           Home (V.Corners (Bottom_Left)))));
   function Home (V : Gap_Value) return Value_Arena is
     (case V.Kind is
         when Gap_Uniform  => Home (V.All_Gap),
         when Gap_Separate => Either (Home (V.Row_Gap), Home (V.Column_Gap)));
   function Home (V : Box_Shadow_Value) return Value_Arena is
     (Either (Either (Home (V.Offset_X), Home (V.Offset_Y)),
              Either (Home (V.Blur_Radius), Home (V.Spread_Radius))));
   function Home is new Nowhere (Transition_Spec);
   function Home is new Nowhere (Float);
   function Home (V : Inset_Value) return Value_Arena is
     (if V.Kind = Fixed then Home (V.Length) else Global_Values);
   function Home (V : Line_Height_Value) return Value_Arena is
     (if V.Kind = LH_Length then Home (V.Height) else Global_Values);
   function Home (V : Flex_Basis_Value) return Value_Arena is
     (if V.Kind = Fixed then Home (V.Size) else Global_Values);
   function Home (V : Object_Position_Value) return Value_Arena is
     (if V.Kind = Length_Pos then Either (Home (V.X_Offset), Home (V.Y_Offset))
      else Global_Values);
   function Home (V : Background_Image_Value) return Value_Arena is
     (case V.Kind is
         when Url_Image             => Arenas.Arena_Of_Id (Natural (V.URI)),
         when Linear_Gradient_Image => Gradient_Arena (V.Gradient),
         when Layered_Images        => Arenas.Arena_Of_Id (Natural (V.Layers)),
         when No_Image | Picture_Image => Global_Values);
   function Home (V : Font_Family_Value) return Value_Arena is
     (if V.Kind = By_Name then Arenas.Arena_Of_Id (Natural (V.Name)) else Global_Values);
   function Home (V : List_Style_Type_Value) return Value_Arena is
     (if V.Kind = List_Style_Custom_String then Arenas.Arena_Of_Id (Natural (V.Marker))
      else Global_Values);
   function Home (V : List_Style_Image_Value) return Value_Arena is
     (if V.Kind = List_Image_URL then Arenas.Arena_Of_Id (Natural (V.URI))
      else Global_Values);
   function Home (V : Content_Value) return Value_Arena is
     (Arenas.Arena_Of_Id (Natural (V.Text)));
   function Home (V : Mask_Size_Value) return Value_Arena is
     (Either (Home (V.Width), Home (V.Height)));
   function Home (R : Value_Ref) return Value_Arena is
     (if Is_Stored (R) then Ref_Arena (R) else Global_Values);
   function Home (V : Decoration_Value) return Value_Arena is
     (Either (Arenas.Arena_Of_Id (Natural (V.Above)),
              (if V.Thickness.Kind = Thickness_Length then Home (V.Thickness.Length)
               else Global_Values)));
   function Home (V : Background_Geometry) return Value_Arena is
     (Either (Arenas.Arena_Of_Id (Natural (V (Layer_Position))),
              Either (Arenas.Arena_Of_Id (Natural (V (Layer_Size))),
                      Arenas.Arena_Of_Id (Natural (V (Layer_Repeat))))));
   function Home (V : Background_Entry) return Value_Arena is
     (case V.Is_Geometry is
         when False =>
           Either (Either (Home (V.Layer.Image), Home (V.Layer.Position)),
                   Either (Home (V.Layer.Size), Arenas.Arena_Of_Id (Natural (V.Layer.Next)))),
         when True  => Home (V.Geometry));
   function Home is new Nowhere (Order_Value);
   function Home is new Nowhere (Z_Index_Value);
   function Home (V : Margin_Value) return Value_Arena is
     (if V.Kind = Fixed then Home (V.Length) else Global_Values);
   function Home (V : Track_Min) return Value_Arena is
     (if V.Kind = By_Length then Home (V.Length) else Global_Values);
   function Home (V : Track_Max) return Value_Arena is
     (if V.Kind = By_Length then Home (V.Length) else Global_Values);
   function Home (V : Grid_Track) return Value_Arena is
     (case V.Form is
         when Track_Minmax      => Either (Home (V.Min), Home (V.Max)),
         when Track_Fit_Content => Home (V.Limit));
   function Home (V : Grid_Track_List) return Value_Arena is
      A : Value_Arena := Arenas.Arena_Of_Id (Natural (V.Names.Names));
   begin
      if V.Repeat.Kind /= No_Auto_Repeat then
         A := Either (A, Arenas.Arena_Of_Id (Natural (V.Repeat.Names.Names)));
      end if;
      for T of V.Tracks (1 .. V.Count) loop
         exit when A /= Global_Values;
         A := Home (T);
      end loop;
      return A;
   end Home;
   function Home (V : Grid_Line_Value) return Value_Arena is
     (Arenas.Arena_Of_Id (Natural (V.Name)));
   function Home (V : Grid_Line_Set) return Value_Arena is
     (Either (Either (Home (V (Row_Start_Line).Line), Home (V (Column_Start_Line).Line)),
              Either (Home (V (Row_End_Line).Line), Home (V (Column_End_Line).Line))));
   function Home (V : Paint_Value) return Value_Arena is
     (if V.Kind = Paint_URL then Arenas.Arena_Of_Id (Natural (V.Reference))
      else Global_Values);

   function Home (V : Dash_Lengths) return Value_Arena is
   begin
      for L of V loop
         if Home (L) /= Global_Values then
            return Home (L);
         end if;
      end loop;
      return Global_Values;
   end Home;

   --  The arena of a value S names, Global_Values for none
   --  (Adi.Value_Arenas.Styles). Its font family is a handle, global.
   function Style_Arena (S : Resolved_Style) return Value_Arena is
      A : Value_Arena := Global_Values;
      procedure Take (B : Value_Arena) is
      begin
         A := Either (A, B);
      end Take;
      function Id (N : Natural) return Value_Arena renames Arenas.Arena_Of_Id;
   begin
      Take (Home (S.Background_Image));
      Take (Home (S.Border_Radius));
      Take (Home (S.Border_Width));
      Take (Home (S.Outline_Width));
      Take (Home (S.Outline_Offset));
      Take (Home (S.Padding));
      for M of S.Margin loop
         Take (Home (M));
      end loop;
      Take (Home (S.Width));
      Take (Home (S.Height));
      Take (Home (S.Min_Width));
      Take (Home (S.Max_Width));
      Take (Home (S.Min_Height));
      Take (Home (S.Max_Height));
      Take (Home (S.Font_Size));
      Take (Home (S.List_Style_Type));
      Take (Home (S.List_Style_Image));
      Take (Home (S.Line_Height));
      Take (Home (S.Top));
      Take (Home (S.Right));
      Take (Home (S.Bottom));
      Take (Home (S.Left));
      Take (Home (S.Content));
      Take (Id (Natural (S.Background_Geometry)));
      Take (Home (S.Mask_Image));
      Take (Home (S.Mask_Size));
      Take (Home (S.Mask_Position));
      Take (Home (S.Translation));
      Take (Id (Natural (S.Decorations)));
      Take (Home (S.Box_Shadow));
      Take (Home (S.Object_Position));
      Take (Home (S.Gap));
      Take (Id (Natural (S.Column_Tracks)));
      Take (Id (Natural (S.Row_Tracks)));
      Take (Id (Natural (S.Auto_Columns)));
      Take (Id (Natural (S.Auto_Rows)));
      Take (Id (Natural (S.Grid_Template_Areas.Template)));
      Take (Home (S.Flex_Basis));
      Take (Id (Natural (S.Grid_Lines)));
      Take (Id (Natural (S.Fill)));
      Take (Id (Natural (S.Stroke)));
      Take (Home (S.Stroke_Width));
      Take (Id (Natural (S.Stroke_Dasharray)));
      Take (Id (Natural (S.Border_Spacing)));
      Take (Home (S.Stroke_Dashoffset));
      return A;
   end Style_Arena;

   --  The index V is held at in the store Field names in open arena A:
   --  added when it is new and A has room, else zero, counted refused.
   generic
      with package Values is new Value_Store (<>);
      with function Field (Set : not null Store_Set_Access)
        return not null access Values.Store;
   function Intern_Local (V : Values.Value_Type; A : Arena_Number) return Natural;

   function Intern_Local (V : Values.Value_Type; A : Arena_Number) return Natural is
      Set : constant Store_Set_Access := Set_For (A);
   begin
      if Set = null then
         return 0;
      end if;
      return Values.Intern_Charged (Field (Set).all, V, A);
   end Intern_Local;

   --  V interned where Place says, as a stored reference. A local one
   --  refused names index zero, which reads as the store's None.
   generic
      with package Values is new Value_Store (<>);
      with function Field (Set : not null Store_Set_Access)
        return not null access Values.Store;
      with function Home (V : Values.Value_Type) return Value_Arena is <>;
   function Store_In (V : Values.Value_Type; Into : Value_Arena) return Value_Ref
   with Inline;

   --  The value id P names, global (an index) or local: the set and the
   --  index are picked, and one read serves both, so a reader stays a
   --  leaf the size it was. A global index past the store raises, as
   --  the store's read did; a local one, or one of a released arena,
   --  reads as None.
   generic
      with package Values is new Value_Store (<>);
      with function Field (Set : not null Store_Set_Access)
        return not null access Values.Store;
   function Read_Id (P : Natural) return Values.Value_Type
   with Inline;

   function Read_Id (P : Natural) return Values.Value_Type is
      A   : constant Value_Arena := Arenas.Arena_Of_Id (P);
      Set : constant Store_Set_Access :=
        (if not Arenas.Is_Local_Id (P) then Global_Set
         elsif A in Arena_Number then Arena_Sets (A)
         else null);
   begin
      if Set = null then
         return Values.None;
      end if;
      return Values.Get_At
        (Field (Set).all,
         (if Arenas.Is_Local_Id (P) then Arenas.Local_Index (P) else P),
         Local => Arenas.Is_Local_Id (P));
   end Read_Id;

   --  The value stored reference R names, as Read_Id reads it.
   generic
      with package Values is new Value_Store (<>);
      with function Field (Set : not null Store_Set_Access)
        return not null access Values.Store;
   function Read_Ref (R : Value_Ref) return Values.Value_Type
   with Inline;

   function Read_Ref (R : Value_Ref) return Values.Value_Type is
      function Read is new Read_Id (Values, Field);
   begin
      return Read (Natural (R and 16#7FFF_FFFF#));
   end Read_Ref;

   function Colors_In (S : not null Store_Set_Access)
     return not null access Color_Values.Store is (S.Colors'Access);
   function Lengths_In (S : not null Store_Set_Access)
     return not null access Length_Values.Store is (S.Lengths'Access);
   function Sizes_In (S : not null Store_Set_Access)
     return not null access Size_Values.Store is (S.Sizes'Access);
   function Boxes_In (S : not null Store_Set_Access)
     return not null access Box_Values.Store is (S.Boxes'Access);
   function Border_Widths_In (S : not null Store_Set_Access)
     return not null access Border_Width_Values.Store is (S.Border_Widths'Access);
   function Border_Colors_In (S : not null Store_Set_Access)
     return not null access Border_Color_Values.Store is (S.Border_Colors'Access);
   function Border_Styles_In (S : not null Store_Set_Access)
     return not null access Border_Style_Values.Store is (S.Border_Styles'Access);
   function Border_Radii_In (S : not null Store_Set_Access)
     return not null access Border_Radius_Values.Store is (S.Border_Radii'Access);
   function Gaps_In (S : not null Store_Set_Access)
     return not null access Gap_Values.Store is (S.Gaps'Access);
   function Shadows_In (S : not null Store_Set_Access)
     return not null access Shadow_Values.Store is (S.Shadows'Access);
   function Transitions_In (S : not null Store_Set_Access)
     return not null access Transition_Values.Store is (S.Transitions'Access);
   function Floats_In (S : not null Store_Set_Access)
     return not null access Float_Kinds.Store is (S.Floats'Access);
   function Insets_In (S : not null Store_Set_Access)
     return not null access Inset_Values.Store is (S.Insets'Access);
   function Line_Heights_In (S : not null Store_Set_Access)
     return not null access Line_Height_Values.Store is (S.Line_Heights'Access);
   function Flex_Bases_In (S : not null Store_Set_Access)
     return not null access Flex_Basis_Values.Store is (S.Flex_Bases'Access);
   function Positions_In (S : not null Store_Set_Access)
     return not null access Object_Position_Values.Store is (S.Positions'Access);
   function Bg_Images_In (S : not null Store_Set_Access)
     return not null access Bg_Image_Values.Store is (S.Bg_Images'Access);
   function Font_Families_In (S : not null Store_Set_Access)
     return not null access Font_Family_Values.Store is (S.Font_Families'Access);
   function List_Types_In (S : not null Store_Set_Access)
     return not null access List_Type_Values.Store is (S.List_Types'Access);
   function List_Images_In (S : not null Store_Set_Access)
     return not null access List_Image_Values.Store is (S.List_Images'Access);
   function Contents_In (S : not null Store_Set_Access)
     return not null access Content_Values.Store is (S.Contents'Access);
   function Mask_Sizes_In (S : not null Store_Set_Access)
     return not null access Mask_Size_Values.Store is (S.Mask_Sizes'Access);
   function Orders_In (S : not null Store_Set_Access)
     return not null access Order_Values.Store is (S.Orders'Access);
   function Z_Indexes_In (S : not null Store_Set_Access)
     return not null access Z_Index_Values.Store is (S.Z_Indexes'Access);
   function Margins_In (S : not null Store_Set_Access)
     return not null access Margin_Values.Store is (S.Margins'Access);
   function Tracks_In (S : not null Store_Set_Access)
     return not null access Track_Values.Store is (S.Tracks'Access);
   function Grid_Lines_In (S : not null Store_Set_Access)
     return not null access Grid_Line_Values.Store is (S.Grid_Lines'Access);
   function Line_Sets_In (S : not null Store_Set_Access)
     return not null access Line_Set_Values.Store is (S.Line_Sets'Access);
   function Backgrounds_In (S : not null Store_Set_Access)
     return not null access Background_Values.Store is (S.Backgrounds'Access);
   function Decorations_In (S : not null Store_Set_Access)
     return not null access Decoration_Values.Store is (S.Decorations'Access);
   function Paints_In (S : not null Store_Set_Access)
     return not null access Paint_Values.Store is (S.Paints'Access);


   -------------------------------------------------
   -- Value references
   -------------------------------------------------

   Store_Bit    : constant Value_Ref := 2 ** 31;
   Payload_Mask : constant Value_Ref := Store_Bit - 1;

   function Stored (I : Positive) return Value_Ref is
     (Value_Ref (I) or Store_Bit);

   function Immediate (P : Natural) return Value_Ref is (Value_Ref (P));

   --  The 31 bits under the stored bit: a value, a global index, or a
   --  local id.
   function Payload (R : Value_Ref) return Natural is
     (Natural (R and Payload_Mask));

   function Is_Stored (R : Value_Ref) return Boolean is
     ((R and Store_Bit) /= 0);

   --  V interned in arena A as a stored reference.
   generic
      with package Values is new Value_Store (<>);
      with function Field (Set : not null Store_Set_Access)
        return not null access Values.Store;
   function Store_Local (V : Values.Value_Type; A : Arena_Number) return Value_Ref;

   function Store_Local (V : Values.Value_Type; A : Arena_Number) return Value_Ref is
      function Local is new Intern_Local (Values, Field);
   begin
      return Stored (Arenas.Local_Id (A, Local (V, A)));
   end Store_Local;

   function Store_In (V : Values.Value_Type; Into : Value_Arena) return Value_Ref is
      --  Out of line: what an intern runs is the global path.
      function Local_Ref is new Store_Local (Values, Field) with No_Inline;

      Where : constant Value_Arena := Place (Home (V), Into);
   begin
      if Where in Arena_Number then
         return Local_Ref (V, Where);
      end if;
      return Stored (Values.Intern (Field (Global_Set).all, V, Global_Values));
   end Store_In;

   function Store_Color is new Store_In (Color_Values, Colors_In);
   function Store_Length is new Store_In (Length_Values, Lengths_In);
   function Store_Size is new Store_In (Size_Values, Sizes_In);
   function Store_Box is new Store_In (Box_Values, Boxes_In);
   function Store_Border_Width is new Store_In (Border_Width_Values, Border_Widths_In);
   function Store_Border_Color is new Store_In (Border_Color_Values, Border_Colors_In);
   function Store_Border_Style is new Store_In (Border_Style_Values, Border_Styles_In);
   function Store_Border_Radius is new Store_In (Border_Radius_Values, Border_Radii_In);
   function Store_Gap is new Store_In (Gap_Values, Gaps_In);
   function Store_Shadow is new Store_In (Shadow_Values, Shadows_In);
   function Store_Transition is new Store_In (Transition_Values, Transitions_In);
   function Store_Float is new Store_In (Float_Kinds, Floats_In);
   function Store_Inset is new Store_In (Inset_Values, Insets_In);
   function Store_Line_Height is new Store_In (Line_Height_Values, Line_Heights_In);
   function Store_Flex_Basis is new Store_In (Flex_Basis_Values, Flex_Bases_In);
   function Store_Position is new Store_In (Object_Position_Values, Positions_In);
   function Store_Bg_Image is new Store_In (Bg_Image_Values, Bg_Images_In);
   function Store_Font_Family is new Store_In (Font_Family_Values, Font_Families_In);
   function Store_List_Type is new Store_In (List_Type_Values, List_Types_In);
   function Store_List_Image is new Store_In (List_Image_Values, List_Images_In);
   function Store_Content is new Store_In (Content_Values, Contents_In);
   function Store_Mask_Size is new Store_In (Mask_Size_Values, Mask_Sizes_In);
   function Store_Order is new Store_In (Order_Values, Orders_In);
   function Store_Z_Index is new Store_In (Z_Index_Values, Z_Indexes_In);
   function Store_Margin is new Store_In (Margin_Values, Margins_In);
   function Store_Tracks is new Store_In (Track_Values, Tracks_In);
   function Store_Decoration is new Store_In (Decoration_Values, Decorations_In);

   --  The readers of a stored reference.
   function Ref_Color is new Read_Ref (Color_Values, Colors_In);
   function Ref_Length is new Read_Ref (Length_Values, Lengths_In);
   function Ref_Size is new Read_Ref (Size_Values, Sizes_In);
   function Ref_Box is new Read_Ref (Box_Values, Boxes_In);
   function Ref_Border_Width is new Read_Ref (Border_Width_Values, Border_Widths_In);
   function Ref_Border_Color is new Read_Ref (Border_Color_Values, Border_Colors_In);
   function Ref_Border_Style is new Read_Ref (Border_Style_Values, Border_Styles_In);
   function Ref_Border_Radius is new Read_Ref (Border_Radius_Values, Border_Radii_In);
   function Ref_Gap is new Read_Ref (Gap_Values, Gaps_In);
   function Ref_Shadow is new Read_Ref (Shadow_Values, Shadows_In);
   function Ref_Transition is new Read_Ref (Transition_Values, Transitions_In);
   function Ref_Float is new Read_Ref (Float_Kinds, Floats_In);
   function Ref_Inset is new Read_Ref (Inset_Values, Insets_In);
   function Ref_Line_Height is new Read_Ref (Line_Height_Values, Line_Heights_In);
   function Ref_Flex_Basis is new Read_Ref (Flex_Basis_Values, Flex_Bases_In);
   function Ref_Position is new Read_Ref (Object_Position_Values, Positions_In);
   function Ref_Bg_Image is new Read_Ref (Bg_Image_Values, Bg_Images_In);
   function Ref_Font_Family is new Read_Ref (Font_Family_Values, Font_Families_In);
   function Ref_List_Type is new Read_Ref (List_Type_Values, List_Types_In);
   function Ref_List_Image is new Read_Ref (List_Image_Values, List_Images_In);
   function Ref_Content is new Read_Ref (Content_Values, Contents_In);
   function Ref_Mask_Size is new Read_Ref (Mask_Size_Values, Mask_Sizes_In);
   function Ref_Order is new Read_Ref (Order_Values, Orders_In);
   function Ref_Z_Index is new Read_Ref (Z_Index_Values, Z_Indexes_In);
   function Ref_Margin is new Read_Ref (Margin_Values, Margins_In);
   function Ref_Grid_Line is new Read_Ref (Grid_Line_Values, Grid_Lines_In);

   --  The readers of an id.
   function Read_Tracks is new Read_Id (Track_Values, Tracks_In);
   function Read_Line_Set is new Read_Id (Line_Set_Values, Line_Sets_In);
   function Read_Background is new Read_Id (Background_Values, Backgrounds_In);
   function Read_Paint is new Read_Id (Paint_Values, Paints_In);
   function Read_Decoration is new Read_Id (Decoration_Values, Decorations_In);

   function Local_Grid_Line is new Intern_Local (Grid_Line_Values, Grid_Lines_In);
   function Local_Line_Set is new Intern_Local (Line_Set_Values, Line_Sets_In);
   function Local_Background is new Intern_Local (Background_Values, Backgrounds_In);
   function Local_Paint is new Intern_Local (Paint_Values, Paints_In);

   -------------------------------------------------
   -- Text
   -------------------------------------------------

   function Intern_Text_In (Text : String; Into : Value_Arena) return CSS_Text_Id is
      Where : constant Value_Arena := Arenas.Destination (Into);
   begin
      if Text'Length = 0 then
         return No_CSS_Text;
      end if;

      if Text'Length > Max_CSS_Text_Length then
         Trace_Text (Text, 0);
         return No_CSS_Text;
      end if;

      declare
         Set  : constant Store_Set_Access := Write_Set (Where);
         Held : Natural;

         function Charged (Count : Natural) return Boolean is
           (Where not in Arena_Number
            or else Arenas.Take (Where, Count, Text_Cost (Text'Length)));
         function Intern is new Intern_In_Store (Charged);
      begin
         if Set = null then
            return No_CSS_Text;
         end if;
         Held := Intern (Set.Texts, Text);
         if Held = 0 then
            Trace_Text (Text, 0);
            return No_CSS_Text;
         end if;
         declare
            Id : constant Natural :=
              (if Where in Arena_Number then Arenas.Local_Id (Where, Held) else Held);
         begin
            Trace_Text (Text, Id);
            return CSS_Text_Id (Id);
         end;
      end;
   end Intern_Text_In;

   --  One entry per distinct text, never released: the store grows
   --  with the vocabulary an application names, not with how often it
   --  names it.
   function Intern_Text (Text : String) return CSS_Text_Id is
   begin
      if Text'Length > Max_CSS_Text_Length then
         Adi.Log.Warning
           ("CSS text of" & Natural'Image (Text'Length)
            & " characters exceeds the" & Natural'Image (Max_CSS_Text_Length)
            & " a style value carries, and is dropped: "
            & Text (Text'First .. Text'First + 39) & "...");
      end if;
      return Intern_Text_In (Text, Scope_Values);
   end Intern_Text;

   function Interned_Texts return Natural is (Text_Count (Global.Texts));

   function Interned_Text_Bytes return Natural is (Text_Bytes (Global.Texts));

   function Local_Text (Id : Natural) return String with No_Inline;

   function Local_Text (Id : Natural) return String is
      Set : constant Store_Set_Access := Set_Of (Arenas.Arena_Of_Id (Id));
   begin
      return (if Set = null then "" else Text_At (Set.Texts, Arenas.Local_Index (Id)));
   end Local_Text;

   procedure Text_Figures (A : Value_Arena; Count, Keys, Chars : out Natural) is
      Set : constant Store_Set_Access := Set_Of (A);
   begin
      Count := 0;
      Keys := 0;
      Chars := 0;
      if Set /= null then
         Count := Text_Count (Set.Texts);
         Keys := Natural (Set.Texts.Index.Length);
         Chars := Length (Set.Texts.Chars);
      end if;
   end Text_Figures;

   function Text_Of (Id : CSS_Text_Id) return String is
     (if Arenas.Is_Local_Id (Natural (Id)) then Local_Text (Natural (Id))
      else Text_At (Global.Texts, Natural (Id)));

   -------------------------------------------------
   -- Gradients
   -------------------------------------------------

   --  The handle of the held gradient equal to V; No_Gradient when V is
   --  new and the store where it goes is full.
   function Shared_Gradient
     (V : Linear_Gradient_Value; Into : Value_Arena) return Gradient_Id
   is
      Key   : constant Ada.Containers.Hash_Type :=
        Gradient_Digest (Value_Hash.Seed, V);
      Where : constant Value_Arena := Arenas.Destination (Into);
      Set   : constant Store_Set_Access := Write_Set (Where);
      Held  : Natural;
   begin
      if Set = null then
         return No_Gradient;
      end if;
      Held := Find_Gradient (Set.Gradients, V, Key);
      if Held > 0 then
         Trace ("gradients", Key, Arenas.Id (Where, Held));
         return To_Gradient_Id (Arenas.Id (Where, Held));
      end if;

      if Where in Arena_Number then
         if not Arenas.Take
                  (Where, Natural (Set.Gradients.Refs.Length), Gradient_Cost)
         then
            Trace ("gradients", Key, 0);
            return No_Gradient;
         end if;
      elsif Natural (Set.Gradients.Refs.Length) >= Max_Gradients then
         if Adi.Build_Profile.Is_Development and then not Gradients_Full_Reported then
            Gradients_Full_Reported := True;
            Adi.Log.Warning
              ("CSS gradient store holds" & Natural'Image (Max_Gradients)
               & " gradients; a new one is dropped and reads as none");
         end if;
         Trace ("gradients", Key, 0);
         return No_Gradient;
      end if;

      Held := Add_Gradient (Set.Gradients, V, Key);
      Trace ("gradients", Key, Arenas.Id (Where, Held));
      return To_Gradient_Id (Arenas.Id (Where, Held));
   end Shared_Gradient;

   function Gradient_Of (G : Gradient_Id) return access constant Linear_Gradient_Value is
      Id    : constant Natural := Gradient_Number (G);
      Local : constant Boolean := Arenas.Is_Local_Id (Id);
      Set   : constant Store_Set_Access :=
        (if Local then Set_Of (Arenas.Arena_Of_Id (Id)) else Global_Set);
      I     : constant Natural := (if Local then Arenas.Local_Index (Id) else Id);
   begin
      if Set = null or else I = 0 or else I > Set.Gradients.Refs.Last_Index then
         return null;
      end if;
      return Set.Gradients.Refs.Element (I);
   end Gradient_Of;

   function Interned_Gradients return Natural is
     (Natural (Global.Gradients.Refs.Length));

   function Interned_Gradient_Bytes return Natural is
     (Gradient_Bytes (Global.Gradients));

   function Linear_Gradient_In
     (Angle : Float; Stops : Gradient_Stop_Array; Count : Natural;
      Into  : Value_Arena) return Background_Image_Value
   is
      Shared : constant Gradient_Id :=
        Shared_Gradient ((Angle      => Angle,
                          Stop_Count => Count,
                          Stops      => Stops), Into);
   begin
      if Shared = No_Gradient then
         return No_Background_Image;
      end if;
      return (Kind => Linear_Gradient_Image, Gradient => Shared);
   end Linear_Gradient_In;

   function Linear_Gradient
     (Angle : Float; Stops : Gradient_Stop_Array; Count : Natural)
      return Background_Image_Value is
     (Linear_Gradient_In (Angle, Stops, Count, Scope_Values));

   -------------------------------------------------
   -- Background layers
   -------------------------------------------------

   --  The id V is held under, zero where an arena refused it.
   function Background_Id (V : Background_Entry) return Natural is
      Where : constant Value_Arena := Place (Home (V), Scope_Values);
   begin
      if Where in Arena_Number then
         declare
            I : constant Natural := Local_Background (V, Where);
         begin
            return (if I = 0 then 0 else Arenas.Local_Id (Where, I));
         end;
      end if;
      return Background_Values.Intern (Global.Backgrounds, V, Global_Values);
   end Background_Id;

   function Background_Layers (First : Background_Layer) return Background_Layers_Id is
     (Background_Layers_Id (Background_Id ((Is_Geometry => False, Layer => First))));

   function Layer_Of (Id : Background_Layers_Id) return Background_Layer is
      V : constant Background_Entry := Read_Background (Natural (Id));
   begin
      return (if V.Is_Geometry then (others => <>) else V.Layer);
   end Layer_Of;

   function Geometry_Id (G : Background_Geometry) return Background_Geometry_Id is
     (if G = [G'Range => No_Background_Layers] then No_Background_Geometry
      else Background_Geometry_Id (Background_Id ((Is_Geometry => True, Geometry => G))));

   function Geometry_Of (Id : Background_Geometry_Id) return Background_Geometry is
      V : constant Background_Entry :=
        (if Id = No_Background_Geometry then (others => <>) else Read_Background (Natural (Id)));
   begin
      return (if V.Is_Geometry then V.Geometry else [others => No_Background_Layers]);
   end Geometry_Of;

   -------------------------------------------------
   -- Grid line sets
   -------------------------------------------------

   --  Each store's refusals are reported once.
   Line_Sets_Full_Reported   : Boolean := False;
   Line_Values_Full_Reported : Boolean := False;

   function Grid_Lines_In (Set : Grid_Line_Set; Into : Value_Arena) return Grid_Lines_Id is
   begin
      if Set = Unnamed_Lines then
         return No_Grid_Lines;
      end if;
      declare
         Where : constant Value_Arena := Place (Home (Set), Into);
      begin
         if Where in Arena_Number then
            declare
               I : constant Natural := Local_Line_Set (Set, Where);
            begin
               return (if I = 0 then No_Grid_Lines
                       else Grid_Lines_Id (Arenas.Local_Id (Where, I)));
            end;
         end if;
      end;
      declare
         Held : constant Natural := Line_Set_Values.Find (Global.Line_Sets, Set);
      begin
         if Held > 0 then
            Line_Set_Values.Trace (Set, Held);
            return Grid_Lines_Id (Held);
         end if;
      end;
      if Line_Set_Values.Count (Global.Line_Sets) >= Max_Grid_Line_Sets then
         if not Line_Sets_Full_Reported then
            Line_Sets_Full_Reported := True;
            Adi.Log.Warning
              ("CSS grid-line store holds" & Natural'Image (Max_Grid_Line_Sets)
               & " sets; a new one is dropped and its lines read as unnamed");
         end if;
         Line_Set_Values.Trace (Set, 0);
         return No_Grid_Lines;
      end if;
      return Grid_Lines_Id
        (Line_Set_Values.Intern (Global.Line_Sets, Set, Global_Values));
   end Grid_Lines_In;

   function Grid_Lines (Set : Grid_Line_Set) return Grid_Lines_Id is
     (Grid_Lines_In (Set, Scope_Values));

   function Lines_Of (Id : Grid_Lines_Id) return Grid_Line_Set is
     (if Id = No_Grid_Lines then Unnamed_Lines
      else Read_Line_Set (Natural (Id)));

   function Interned_Grid_Line_Sets return Natural is
     (Line_Set_Values.Count (Global.Line_Sets));
   function Interned_Grid_Line_Values return Natural is
     (Grid_Line_Values.Count (Global.Grid_Lines));

   -------------------------------------------------
   -- Paints
   -------------------------------------------------

   --  A url paint's fallback color is black unless it is read, so equal
   --  paints are one entry however they were spelt.
   function Intern_Paint_In (V : Paint_Value; Into : Value_Arena) return Paint_Id is
      Canonical : constant Paint_Value :=
        (if V.Kind = Paint_URL and then V.Fallback /= Fallback_Color
         then (Kind           => Paint_URL,
               Reference      => V.Reference,
               Fallback       => V.Fallback,
               Fallback_Color => C (Black))
         else V);
      Where : constant Value_Arena := Place (Home (Canonical), Into);
   begin
      if Where in Arena_Number then
         declare
            I : constant Natural := Local_Paint (Canonical, Where);
         begin
            return (if I = 0 then No_Paint else Paint_Id (Arenas.Local_Id (Where, I - 1)));
         end;
      end if;
      declare
         Held : constant Natural := Paint_Values.Find (Global.Paints, Canonical);
      begin
         if Held /= 0 then
            Paint_Values.Trace (Canonical, Held);
            return Paint_Id (Held - 1);
         elsif Paint_Values.Count (Global.Paints) >= Max_Paints then
            Adi.Log.Warning
              ("CSS paint store holds" & Natural'Image (Max_Paints)
               & " paints; a new one is dropped and reads as none");
            Paint_Values.Trace (Canonical, 0);
            return No_Paint;
         end if;
      end;
      return Paint_Id
        (Paint_Values.Intern (Global.Paints, Canonical, Global_Values) - 1);
   end Intern_Paint_In;

   function Intern_Paint (V : Paint_Value) return Paint_Id is
     (Intern_Paint_In (V, Scope_Values));

   --  A local paint id's index is its entry's less one, as a global
   --  one's is.
   function Paint_Of (Id : Paint_Id) return Paint_Value is
     (if not Arenas.Is_Local_Id (Natural (Id))
        and then Natural (Id) >= Paint_Values.Count (Global.Paints)
      then (Kind => Paint_None)
      else Read_Paint (Natural (Id) + 1));

   function Paint_URL
     (Reference : String;
      Fallback  : Paint_Fallback := No_Fallback;
      Color     : Color_Value    := C (Black)) return Paint_Id is
     (Intern_Paint_In
        ((Kind           => Paint_URL,
          Reference      => Intern_Text_In (Reference, Scope_Values),
          Fallback       => Fallback,
          Fallback_Color => Color), Scope_Values));

   function Interned_Paints return Natural is (Paint_Values.Count (Global.Paints));
   function Interned_Paint_Bytes return Natural is
     (Paint_Values.Bytes (Global.Paints));

   function Seed_Paints return Boolean is
     (Intern_Paint ((Kind => Paint_None)) = No_Paint
      and then Intern_Paint ((Kind => Paint_Color, Color => C (Black)))
                 = Black_Paint
      and then Intern_Paint ((Kind => Paint_Context_Fill))
                 = Context_Fill_Paint
      and then Intern_Paint ((Kind => Paint_Context_Stroke))
                 = Context_Stroke_Paint);

   Paints_Seeded : constant Boolean := Seed_Paints;
   pragma Assert (Paints_Seeded);

   -------------------------------------------------
   -- Dash arrays
   -------------------------------------------------

   function Dash_Count_At (S : Dash_Store; I : Natural) return Natural is
     (if I = 0 or else I > S.Spans.Last_Index then 0
      else S.Spans.Element (I).Count);

   function Holds (S : Dash_Store; I : Positive; Lengths : Dash_Lengths)
     return Boolean is
     (Dash_Count_At (S, I) = Lengths'Length
      and then (for all K in Lengths'Range =>
                  S.Lengths.Element (S.Spans.Element (I).First + K - Lengths'First)
                    = Lengths (K)));

   procedure Trace_Dashes (Key : Digest; Id : Natural) with Inline is
   begin
      Trace ("dash_arrays", Key, Id);
   end Trace_Dashes;

   function Local_Dashes (Id : Natural) return Natural is
     (Arenas.Local_Index (Id));

   function Dash_Count (Id : Dash_Array_Id) return Natural is
   begin
      if Arenas.Is_Local_Id (Natural (Id)) then
         declare
            Set : constant Store_Set_Access := Set_Of (Arenas.Arena_Of_Id (Natural (Id)));
         begin
            return (if Set = null then 0
                    else Dash_Count_At (Set.Dashes, Local_Dashes (Natural (Id))));
         end;
      end if;
      return Dash_Count_At (Global.Dashes, Natural (Id));
   end Dash_Count;

   function Dash_At (Id : Dash_Array_Id; I : Positive) return Length_Value is
   begin
      if not Arenas.Is_Local_Id (Natural (Id)) then
         return Global.Dashes.Lengths.Element
           (Global.Dashes.Spans.Element (Positive (Id)).First + I - 1);
      end if;
      declare
         Set : constant Store_Set_Access := Set_Of (Arenas.Arena_Of_Id (Natural (Id)));
         N   : constant Natural := Local_Dashes (Natural (Id));
      begin
         if Set = null or else I > Dash_Count_At (Set.Dashes, N) then
            return Zero_Length;
         end if;
         return Set.Dashes.Lengths.Element (Set.Dashes.Spans.Element (N).First + I - 1);
      end;
   end Dash_At;

   function Dashes (Lengths : Dash_Lengths) return Dash_Array_Id is
      use Dash_Index_Maps;
      Into : constant Value_Arena := Scope_Values;
      Key : Digest := Mix (Seed, Digest (Lengths'Length));
   begin
      if Lengths'Length = 0 then
         return No_Dashes;
      end if;

      for L of Lengths loop
         Key := Add (Key, L);
      end loop;

      if Write_Set (Place (Home (Lengths), Into)) = null then
         return No_Dashes;
      end if;

      declare
         Where  : constant Value_Arena := Place (Home (Lengths), Into);
         Local  : constant Boolean := Where in Arena_Number;
         S      : Dash_Store renames Write_Set (Where).Dashes;
         Bucket : constant Cursor := S.Index.Find (Key);

         function Named (I : Natural) return Natural is
           (if Local and then I > 0 then Arenas.Local_Id (Where, I) else I);
      begin
         if Has_Element (Bucket) then
            for Id of Element (Bucket) loop
               if Holds (S, Positive (Id), Lengths) then
                  Trace_Dashes (Key, Named (Natural (Id)));
                  return Dash_Array_Id (Named (Natural (Id)));
               end if;
            end loop;
         end if;

         if Local then
            if not Arenas.Take
                     (Where, S.Spans.Last_Index,
                      Lengths'Length * Length_Value'Max_Size_In_Storage_Elements
                      + Arenas.Entry_Overhead)
            then
               Trace_Dashes (Key, 0);
               return No_Dashes;
            end if;
         elsif S.Spans.Last_Index >= Max_Dash_Arrays then
            Adi.Log.Warning
              ("CSS dash-array store holds" & Natural'Image (Max_Dash_Arrays)
               & " lists; a new one is dropped and reads as none");
            Trace_Dashes (Key, 0);
            return No_Dashes;
         end if;

         for L of Lengths loop
            S.Lengths.Append (L);
         end loop;
         S.Spans.Append
           (Dash_Span'(First => S.Lengths.Last_Index - Lengths'Length + 1,
             Count => Lengths'Length));

         declare
            Fresh_Id : constant Dash_Array_Id :=
              Dash_Array_Id (S.Spans.Last_Index);
         begin
            if Has_Element (Bucket) then
               S.Index.Reference (Bucket).Append (Fresh_Id);
            else
               declare
                  Fresh : Dash_Id_Vectors.Vector;
               begin
                  Fresh.Append (Fresh_Id);
                  S.Index.Insert (Key, Fresh);
               end;
            end if;
            Trace_Dashes (Key, Named (Natural (Fresh_Id)));
            return Dash_Array_Id (Named (Natural (Fresh_Id)));
         end;
      end;
   end Dashes;

   function Dash_Bytes (S : Dash_Store) return Natural is
      Link  : constant Natural := Standard'Address_Size / 8;
      Bytes : Natural :=
        Natural (S.Lengths.Capacity)
          * Length_Value'Max_Size_In_Storage_Elements
        + Natural (S.Spans.Capacity)
          * Dash_Span'Max_Size_In_Storage_Elements
        + Natural (S.Index.Capacity) * Link;
   begin
      for Ids of S.Index loop
         Bytes := Bytes
           + Ada.Containers.Hash_Type'Max_Size_In_Storage_Elements
           + Dash_Id_Vectors.Vector'Max_Size_In_Storage_Elements + Link
           + Natural (Ids.Capacity) * Dash_Array_Id'Max_Size_In_Storage_Elements;
      end loop;
      return Bytes;
   end Dash_Bytes;

   function Interned_Dash_Arrays return Natural is (Global.Dashes.Spans.Last_Index);

   function Interned_Dash_Array_Bytes return Natural is (Dash_Bytes (Global.Dashes));

   -------------------------------------------------
   -- Store figures
   -------------------------------------------------

   --  A value store of Set, by name.
   function Shape_Of (Set : Store_Set; Store : Stats.Value_Store_Name)
     return Store_Shape is
     (case Store is
         when Color_Store            => Color_Values.Shape (Set.Colors),
         when Length_Store           => Length_Values.Shape (Set.Lengths),
         when Size_Store             => Size_Values.Shape (Set.Sizes),
         when Box_Store              => Box_Values.Shape (Set.Boxes),
         when Border_Width_Store     => Border_Width_Values.Shape (Set.Border_Widths),
         when Border_Color_Store     => Border_Color_Values.Shape (Set.Border_Colors),
         when Border_Style_Store     => Border_Style_Values.Shape (Set.Border_Styles),
         when Border_Radius_Store    => Border_Radius_Values.Shape (Set.Border_Radii),
         when Gap_Store              => Gap_Values.Shape (Set.Gaps),
         when Shadow_Store           => Shadow_Values.Shape (Set.Shadows),
         when Transition_Store       => Transition_Values.Shape (Set.Transitions),
         when Float_Store            => Float_Kinds.Shape (Set.Floats),
         when Inset_Store            => Inset_Values.Shape (Set.Insets),
         when Line_Height_Store      => Line_Height_Values.Shape (Set.Line_Heights),
         when Flex_Basis_Store       => Flex_Basis_Values.Shape (Set.Flex_Bases),
         when Object_Position_Store  => Object_Position_Values.Shape (Set.Positions),
         when Background_Image_Store => Bg_Image_Values.Shape (Set.Bg_Images),
         when Font_Family_Store      => Font_Family_Values.Shape (Set.Font_Families),
         when List_Style_Type_Store  => List_Type_Values.Shape (Set.List_Types),
         when List_Style_Image_Store => List_Image_Values.Shape (Set.List_Images),
         when Content_Store          => Content_Values.Shape (Set.Contents),
         when Mask_Size_Store        => Mask_Size_Values.Shape (Set.Mask_Sizes),
         when Order_Store            => Order_Values.Shape (Set.Orders),
         when Z_Index_Store          => Z_Index_Values.Shape (Set.Z_Indexes),
         when Margin_Store           => Margin_Values.Shape (Set.Margins),
         when Grid_Track_Store       => Track_Values.Shape (Set.Tracks),
         when Grid_Line_Store        => Grid_Line_Values.Shape (Set.Grid_Lines),
         when Grid_Line_Set_Store    => Line_Set_Values.Shape (Set.Line_Sets),
         when Background_Layer_Store => Background_Values.Shape (Set.Backgrounds),
         when Decoration_Store       => Decoration_Values.Shape (Set.Decorations),
         when Paint_Store            => Paint_Values.Shape (Set.Paints));

   function Store_Entries (Store : Stats.Value_Store_Name) return Natural is
     (Natural (Shape_Of (Global, Store).Count));

   function Store_Entry_Bytes (Store : Stats.Value_Store_Name) return Natural is
      S : constant Store_Shape := Shape_Of (Global, Store);
   begin
      return Natural (S.Count) * S.Value_Size;
   end Store_Entry_Bytes;

   --  Each bucket's index vector is taken at its length, which is what
   --  keeps this from walking the index.
   function Store_Held_Bytes (Store : Stats.Value_Store_Name) return Natural is
      Link : constant Natural := Standard'Address_Size / 8;
      S    : constant Store_Shape := Shape_Of (Global, Store);
   begin
      return Natural (S.Capacity) * S.Value_Size + Natural (S.Slots) * Link
        + Natural (S.Buckets)
          * (Ada.Containers.Hash_Type'Max_Size_In_Storage_Elements
             + S.Index_Size + Link)
        + Natural (S.Count) * Positive'Max_Size_In_Storage_Elements;
   end Store_Held_Bytes;

   function Interned_Values return Natural is
      Total : Natural := 0;
   begin
      for S in Stats.Value_Store_Name loop
         if S /= Paint_Store then
            Total := Total + Store_Entries (S);
         end if;
      end loop;
      return Total;
   end Interned_Values;

   function Interned_Value_Bytes return Natural is
      Total : Natural := 0;
   begin
      for S in Stats.Value_Store_Name loop
         if S /= Paint_Store then
            Total := Total + Store_Entry_Bytes (S);
         end if;
      end loop;
      return Total;
   end Interned_Value_Bytes;

   --  Every entry an arena holds: its value stores, text, gradients and
   --  dash arrays.
   function Arena_Value_Count (A : Value_Arena) return Natural is
      Total : Natural := 0;
   begin
      if A not in Arena_Number or else Arena_Sets (A) = null then
         return 0;
      end if;
      declare
         Set : Store_Set renames Arena_Sets (A).all;
      begin
         for S in Stats.Value_Store_Name loop
            Total := Total + Natural (Shape_Of (Set, S).Count);
         end loop;
         return Total + Text_Count (Set.Texts)
           + Natural (Set.Gradients.Refs.Length) + Set.Dashes.Spans.Last_Index;
      end;
   end Arena_Value_Count;


   --  What an immediate holds a number as: a whole magnitude in sixteen
   --  bits, which is what the lengths and the flex factors a stylesheet
   --  writes are. Anything else -- a fraction, a negative, a magnitude
   --  past the bound, a NaN -- reaches the store and reads back exact.
   Whole_Limit : constant := 65_535;

   function Fits_Whole (F : Float) return Boolean is
     (F >= 0.0 and then F <= Float (Whole_Limit)
      and then F = Float'Truncation (F));

   function Whole (F : Float) return Natural is
     (Natural (Float'Truncation (F)));

   ---------------------------------------------------------------------
   --  Colours: a name, or a channel triple in eight bits each. An
   --  alpha, or a channel past 255, reaches the store.
   ---------------------------------------------------------------------

   Color_Named_Tag : constant := 0;
   Color_RGB_Tag   : constant := 1;
   Color_Tag_Unit  : constant := 2 ** 24;

   function Intern (V : Color_Value) return Value_Ref is
   begin
      case V.Kind is
         when Named =>
            return Immediate
              (Color_Named_Tag * Color_Tag_Unit + Named_Color'Pos (V.Name));
         when RGB =>
            if V.R <= 255 and then V.G <= 255 and then V.B <= 255 then
               return Immediate
                 (Color_RGB_Tag * Color_Tag_Unit
                  + V.R * 2 ** 16 + V.G * 2 ** 8 + V.B);
            end if;
         when RGBA =>
            null;
      end case;
      return Store_Color (V, Scope_Values);
   end Intern;

   function Color_Of (R : Value_Ref) return Color_Value is
   begin
      if Is_Stored (R) then
         return Ref_Color (R);
      end if;

      declare
         Bits : constant Natural := Payload (R) mod Color_Tag_Unit;
      begin
         if Payload (R) / Color_Tag_Unit = Color_Named_Tag then
            return C (Named_Color'Val (Bits));
         end if;
         return RGB (Bits / 2 ** 16, (Bits / 2 ** 8) mod 256, Bits mod 256);
      end;
   end Color_Of;

   ---------------------------------------------------------------------
   --  Lengths and the bare floats: the unit beside a whole magnitude.
   ---------------------------------------------------------------------

   Length_Unit_Unit : constant := 2 ** 16;

   function Intern (V : Length_Value) return Value_Ref is
     (if Fits_Whole (V.Amount)
      then Immediate
        (CSS_Unit'Pos (V.Unit) * Length_Unit_Unit + Whole (V.Amount))
      else Store_Length (V, Scope_Values));

   function Length_Of (R : Value_Ref) return Length_Value is
     (if Is_Stored (R) then Ref_Length (R)
      else (Amount => Float (Payload (R) mod Length_Unit_Unit),
            Unit   => CSS_Unit'Val (Payload (R) / Length_Unit_Unit)));

   function Intern_Float (V : Float) return Value_Ref is
     (if Fits_Whole (V) then Immediate (Whole (V))
      else Store_Float (V, Scope_Values));

   function Float_Of (R : Value_Ref) return Float is
     (if Is_Stored (R) then Ref_Float (R)
      else Float (Payload (R)));

   function Intern (V : Opacity_Value) return Value_Ref is
     (Intern_Float (Float (V)));

   function Opacity_Of (R : Value_Ref) return Opacity_Value is
     (Opacity_Value (Float_Of (R)));

   function Intern (V : Flex_Grow_Value) return Value_Ref is
     (Intern_Float (Float (V)));

   function Flex_Grow_Of (R : Value_Ref) return Flex_Grow_Value is
     (Flex_Grow_Value (Float_Of (R)));

   function Intern (V : Flex_Shrink_Value) return Value_Ref is
     (Intern_Float (Float (V)));

   function Flex_Shrink_Of (R : Value_Ref) return Flex_Shrink_Value is
     (Flex_Shrink_Value (Float_Of (R)));

   ---------------------------------------------------------------------
   --  The values that always reach a store.
   ---------------------------------------------------------------------

   function Intern (V : Size_Value) return Value_Ref is
     (Store_Size (V, Scope_Values));
   function Size_Of (R : Value_Ref) return Size_Value is
     (Ref_Size (R));

   function Intern (V : CSS_Box_Value) return Value_Ref is
     (Store_Box (V, Scope_Values));
   function Box_Of (R : Value_Ref) return CSS_Box_Value is
     (Ref_Box (R));

   function Intern (V : Border_Width_Value) return Value_Ref is
     (Store_Border_Width (V, Scope_Values));
   function Border_Width_Of (R : Value_Ref) return Border_Width_Value is
     (Ref_Border_Width (R));

   function Intern (V : Border_Color_Value) return Value_Ref is
     (Store_Border_Color (V, Scope_Values));
   function Border_Color_Of (R : Value_Ref) return Border_Color_Value is
     (Ref_Border_Color (R));

   function Intern (V : Border_Style_Value) return Value_Ref is
     (Store_Border_Style (V, Scope_Values));
   function Border_Style_Of (R : Value_Ref) return Border_Style_Value is
     (Ref_Border_Style (R));

   function Intern (V : Border_Radius_Value) return Value_Ref is
     (Store_Border_Radius (V, Scope_Values));
   function Border_Radius_Of (R : Value_Ref) return Border_Radius_Value is
     (Ref_Border_Radius (R));

   function Intern (V : Gap_Value) return Value_Ref is
     (Store_Gap (V, Scope_Values));
   function Gap_Of (R : Value_Ref) return Gap_Value is
     (Ref_Gap (R));

   function Intern (V : Box_Shadow_Value) return Value_Ref is
     (Store_Shadow (V, Scope_Values));
   function Box_Shadow_Of (R : Value_Ref) return Box_Shadow_Value is
     (Ref_Shadow (R));

   function Intern (V : Transition_Spec) return Value_Ref is
     (Store_Transition (V, Scope_Values));
   function Transition_Of (R : Value_Ref) return Transition_Spec is
     (Ref_Transition (R));

   function Intern (V : Inset_Value) return Value_Ref is
     (Store_Inset (V, Scope_Values));
   function Inset_Of (R : Value_Ref) return Inset_Value is
     (Ref_Inset (R));

   function Intern (V : Line_Height_Value) return Value_Ref is
     (Store_Line_Height (V, Scope_Values));
   function Line_Height_Of (R : Value_Ref) return Line_Height_Value is
     (Ref_Line_Height (R));

   function Intern (V : Flex_Basis_Value) return Value_Ref is
     (Store_Flex_Basis (V, Scope_Values));
   function Flex_Basis_Of (R : Value_Ref) return Flex_Basis_Value is
     (Ref_Flex_Basis (R));

   function Intern (V : Object_Position_Value) return Value_Ref is
     (Store_Position (V, Scope_Values));
   function Object_Position_Of (R : Value_Ref) return Object_Position_Value is
     (Ref_Position (R));

   function Intern (V : Background_Image_Value) return Value_Ref is
     (Store_Bg_Image (V, Scope_Values));
   function Background_Image_Of (R : Value_Ref)
     return Background_Image_Value is
     (Ref_Bg_Image (R));

   function Intern (V : Font_Family_Value) return Value_Ref is
     (Store_Font_Family (V, Scope_Values));
   function Font_Family_Of (R : Value_Ref) return Font_Family_Value is
     (Ref_Font_Family (R));

   function Intern (V : Content_Value) return Value_Ref is
     (Store_Content (V, Scope_Values));
   function Content_Of (R : Value_Ref) return Content_Value is
     (Ref_Content (R));
   function Intern (V : Mask_Size_Value) return Value_Ref is
     (Store_Mask_Size (V, Scope_Values));
   function Mask_Size_Of (R : Value_Ref) return Mask_Size_Value is
     (Ref_Mask_Size (R));

   function Intern (V : List_Style_Type_Value) return Value_Ref is
     (Store_List_Type (V, Scope_Values));
   function List_Style_Type_Of (R : Value_Ref) return List_Style_Type_Value is
     (Ref_List_Type (R));

   function Intern (V : List_Style_Image_Value) return Value_Ref is
     (Store_List_Image (V, Scope_Values));
   function List_Style_Image_Of (R : Value_Ref)
     return List_Style_Image_Value is
     (Ref_List_Image (R));

   ---------------------------------------------------------------------
   --  The one signed value: non-negative in the reference, the rest in
   --  a store.
   ---------------------------------------------------------------------

   function Intern (V : Order_Value) return Value_Ref is
     (if V >= 0 then Immediate (Natural (V))
      else Store_Order (V, Scope_Values));

   function Order_Of (R : Value_Ref) return Order_Value is
     (if Is_Stored (R) then Ref_Order (R)
      else Order_Value (Payload (R)));

   ---------------------------------------------------------------------
   --  The enumerations, which are their own reference.
   ---------------------------------------------------------------------

   function Intern (V : Display_Value) return Value_Ref is
     (Immediate (Display_Value'Pos (V)));
   function Display_Of (R : Value_Ref) return Display_Value is
     (Display_Value'Val (Payload (R)));

   function Intern (V : Overflow_Value) return Value_Ref is
     (Immediate (Overflow_Value'Pos (V)));
   function Overflow_Of (R : Value_Ref) return Overflow_Value is
     (Overflow_Value'Val (Payload (R)));

   function Intern (V : Cursor_Value) return Value_Ref is
     (Immediate (Cursor_Value'Pos (V)));
   function Cursor_Of (R : Value_Ref) return Cursor_Value is
     (Cursor_Value'Val (Payload (R)));

   function Intern (V : Text_Align_Value) return Value_Ref is
     (Immediate (Text_Align_Value'Pos (V)));
   function Text_Align_Of (R : Value_Ref) return Text_Align_Value is
     (Text_Align_Value'Val (Payload (R)));

   function Intern (V : Text_Wrap_Mode_Value) return Value_Ref is
     (Immediate (Text_Wrap_Mode_Value'Pos (V)));
   function Text_Wrap_Mode_Of (R : Value_Ref) return Text_Wrap_Mode_Value is
     (Text_Wrap_Mode_Value'Val (Payload (R)));

   function Intern (V : Font_Weight_Value) return Value_Ref is
     (Immediate (Font_Weight_Value'Pos (V)));
   function Font_Weight_Of (R : Value_Ref) return Font_Weight_Value is
     (Font_Weight_Value'Val (Payload (R)));

   function Intern (V : Flex_Direction_Value) return Value_Ref is
     (Immediate (Flex_Direction_Value'Pos (V)));
   function Flex_Direction_Of (R : Value_Ref) return Flex_Direction_Value is
     (Flex_Direction_Value'Val (Payload (R)));

   function Intern (V : Justify_Content_Value) return Value_Ref is
     (Immediate (Justify_Content_Value'Pos (V)));
   function Justify_Content_Of (R : Value_Ref) return Justify_Content_Value is
     (Justify_Content_Value'Val (Payload (R)));

   function Intern (V : Align_Items_Value) return Value_Ref is
     (Immediate (Align_Items_Value'Pos (V)));
   function Align_Items_Of (R : Value_Ref) return Align_Items_Value is
     (Align_Items_Value'Val (Payload (R)));

   function Intern (V : Position_Value) return Value_Ref is
     (Immediate (Position_Value'Pos (V)));
   function Position_Of (R : Value_Ref) return Position_Value is
     (Position_Value'Val (Payload (R)));

   function Intern (V : Visibility_Value) return Value_Ref is
     (Immediate (Visibility_Value'Pos (V)));
   function Visibility_Of (R : Value_Ref) return Visibility_Value is
     (Visibility_Value'Val (Payload (R)));
   function Intern (V : Float_Kind) return Value_Ref is
     (Immediate (Float_Kind'Pos (V)));
   function Float_Kind_Of (R : Value_Ref) return Float_Kind is
     (Float_Kind'Val (Payload (R)));
   function Intern (V : Clear_Kind) return Value_Ref is
     (Immediate (Clear_Kind'Pos (V)));
   function Clear_Of (R : Value_Ref) return Clear_Kind is
     (Clear_Kind'Val (Payload (R)));

   function Intern (V : Outline_Style_Kind) return Value_Ref is
     (Immediate (Outline_Style_Kind'Pos (V)));
   function Outline_Style_Of (R : Value_Ref) return Outline_Style_Kind is
     (Outline_Style_Kind'Val (Payload (R)));

   function Intern (V : Font_Style_Value) return Value_Ref is
     (Immediate (Font_Style_Value'Pos (V)));
   function Font_Style_Of (R : Value_Ref) return Font_Style_Value is
     (Font_Style_Value'Val (Payload (R)));

   function Intern (V : Vertical_Align_Value) return Value_Ref is
     (Immediate (Vertical_Align_Value'Pos (V)));
   function Vertical_Align_Of (R : Value_Ref) return Vertical_Align_Value is
     (Vertical_Align_Value'Val (Payload (R)));

   function Intern (V : Text_Decoration_Value) return Value_Ref is
     (Immediate (Text_Decoration_Value'Pos (V)));
   function Text_Decoration_Of (R : Value_Ref) return Text_Decoration_Value is
     (Text_Decoration_Value'Val (Payload (R)));

   function Intern (V : Text_Decoration_Style_Value) return Value_Ref is
     (Immediate (Text_Decoration_Style_Value'Pos (V)));
   function Text_Decoration_Style_Of (R : Value_Ref) return Text_Decoration_Style_Value is
     (Text_Decoration_Style_Value'Val (Payload (R)));

   --  A length is its own reference, a keyword past the last unit's.
   Thickness_Keywords : constant := (CSS_Unit'Pos (CSS_Unit'Last) + 1) * Length_Unit_Unit;

   function Intern (V : Decoration_Thickness_Value) return Value_Ref is
     (if V.Kind = Thickness_Length then Intern (V.Length)
      else Immediate (Thickness_Keywords + Decoration_Thickness_Kind'Pos (V.Kind)));
   function Decoration_Thickness_Of (R : Value_Ref) return Decoration_Thickness_Value is
     (if Is_Stored (R) or else Payload (R) < Thickness_Keywords
      then (Thickness_Length, Length_Of (R))
      elsif Payload (R) = Thickness_Keywords + Decoration_Thickness_Kind'Pos (Thickness_Inherit)
      then (Kind => Thickness_Inherit)
      else (Kind => Thickness_Auto));

   function Intern (V : Decoration_Value) return Decorations_Id is
     (Decorations_Id (Payload (Store_Decoration (V, Scope_Values))));
   function Decoration_Of (Id : Decorations_Id) return Decoration_Value is
     (if Id = No_Decorations then (others => <>) else Read_Decoration (Natural (Id)));

   function Intern (V : List_Style_Position_Value) return Value_Ref is
     (Immediate (List_Style_Position_Value'Pos (V)));
   function List_Style_Position_Of (R : Value_Ref)
     return List_Style_Position_Value is
     (List_Style_Position_Value'Val (Payload (R)));

   function Intern (V : White_Space_Value) return Value_Ref is
     (Immediate (White_Space_Value'Pos (V)));
   function White_Space_Of (R : Value_Ref) return White_Space_Value is
     (White_Space_Value'Val (Payload (R)));
   function Intern (V : Direction_Value) return Value_Ref is
     (Immediate (Direction_Value'Pos (V)));
   function Direction_Of (R : Value_Ref) return Direction_Value is
     (Direction_Value'Val (Payload (R)));
   function Intern (V : Unicode_Bidi_Value) return Value_Ref is
     (Immediate (Unicode_Bidi_Value'Pos (V)));
   function Unicode_Bidi_Of (R : Value_Ref) return Unicode_Bidi_Value is
     (Unicode_Bidi_Value'Val (Payload (R)));

   function Intern (V : Text_Overflow_Value) return Value_Ref is
     (Immediate (Text_Overflow_Value'Pos (V)));
   function Text_Overflow_Of (R : Value_Ref) return Text_Overflow_Value is
     (Text_Overflow_Value'Val (Payload (R)));

   function Intern (V : Object_Fit_Value) return Value_Ref is
     (Immediate (Object_Fit_Value'Pos (V)));
   function Object_Fit_Of (R : Value_Ref) return Object_Fit_Value is
     (Object_Fit_Value'Val (Payload (R)));

   function Intern (V : Flex_Wrap_Value) return Value_Ref is
     (Immediate (Flex_Wrap_Value'Pos (V)));
   function Flex_Wrap_Of (R : Value_Ref) return Flex_Wrap_Value is
     (Flex_Wrap_Value'Val (Payload (R)));

   function Intern (V : Align_Self_Value) return Value_Ref is
     (Immediate (Align_Self_Value'Pos (V)));
   function Align_Self_Of (R : Value_Ref) return Align_Self_Value is
     (Align_Self_Value'Val (Payload (R)));
   function Intern (V : Justify_Value) return Value_Ref is
     (Immediate (Justify_Value'Pos (V)));
   function Justify_Of (R : Value_Ref) return Justify_Value is
     (Justify_Value'Val (Payload (R)));

   function Intern (V : Align_Content_Value) return Value_Ref is
     (Immediate (Align_Content_Value'Pos (V)));
   function Align_Content_Of (R : Value_Ref) return Align_Content_Value is
     (Align_Content_Value'Val (Payload (R)));

   ---------------------------------------------------------------------
   --  The grid counts and lines, each a Natural, which is exactly what
   --  a reference's payload holds.
   ---------------------------------------------------------------------

   function Intern (V : Grid_Columns_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Columns_Of (R : Value_Ref) return Grid_Columns_Value is
     (Grid_Columns_Value (Payload (R)));

   function Intern (V : Grid_Rows_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Rows_Of (R : Value_Ref) return Grid_Rows_Value is
     (Grid_Rows_Value (Payload (R)));

   function Intern (V : Grid_Column_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Column_Of (R : Value_Ref) return Grid_Column_Value is
     (Grid_Column_Value (Payload (R)));

   function Intern (V : Grid_Row_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Row_Of (R : Value_Ref) return Grid_Row_Value is
     (Grid_Row_Value (Payload (R)));

   function Intern (V : Grid_Column_Span_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Column_Span_Of (R : Value_Ref)
     return Grid_Column_Span_Value is
     (Grid_Column_Span_Value (Payload (R)));

   function Intern (V : Grid_Row_Span_Value) return Value_Ref is
     (Immediate (Natural (V)));
   function Grid_Row_Span_Of (R : Value_Ref) return Grid_Row_Span_Value is
     (Grid_Row_Span_Value (Payload (R)));

   function Intern (V : Grid_Areas_Value) return Value_Ref is
     (Immediate (Natural (V.Template)));
   function Grid_Areas_Of (R : Value_Ref) return Grid_Areas_Value is
     ((Template => CSS_Text_Id (Payload (R))));

   function Intern (V : Grid_Area_Value) return Value_Ref is
     (Immediate (Natural (V.Name)));
   function Grid_Area_Of (R : Value_Ref) return Grid_Area_Value is
     ((Name => CSS_Text_Id (Payload (R))));

   ---------------------------------------------------------------------
   --  SVG painting. A paint and a dash list are handles into their own
   --  stores, each a Natural; the miter limit is a float.
   ---------------------------------------------------------------------

   function Intern (V : Paint_Id) return Value_Ref is
     (Immediate (Natural (V)));
   function Paint_Id_Of (R : Value_Ref) return Paint_Id is
     (Paint_Id (Payload (R)));

   function Intern (V : Dash_Array_Id) return Value_Ref is
     (Immediate (Natural (V)));
   function Dash_Array_Of (R : Value_Ref) return Dash_Array_Id is
     (Dash_Array_Id (Payload (R)));

   function Intern (V : Background_Layers_Id) return Value_Ref is
     (Immediate (Natural (V)));
   function Background_Layers_Of (R : Value_Ref) return Background_Layers_Id is
     (Background_Layers_Id (Payload (R)));

   function Intern (V : Fill_Rule_Value) return Value_Ref is
     (Immediate (Fill_Rule_Value'Pos (V)));
   function Fill_Rule_Of (R : Value_Ref) return Fill_Rule_Value is
     (Fill_Rule_Value'Val (Payload (R)));

   function Intern (V : Stroke_Linecap_Value) return Value_Ref is
     (Immediate (Stroke_Linecap_Value'Pos (V)));
   function Stroke_Linecap_Of (R : Value_Ref) return Stroke_Linecap_Value is
     (Stroke_Linecap_Value'Val (Payload (R)));

   function Intern (V : Stroke_Linejoin_Value) return Value_Ref is
     (Immediate (Stroke_Linejoin_Value'Pos (V)));
   function Stroke_Linejoin_Of (R : Value_Ref) return Stroke_Linejoin_Value is
     (Stroke_Linejoin_Value'Val (Payload (R)));

   function Intern (V : Miter_Limit_Value) return Value_Ref is
     (Intern_Float (Float (V)));
   function Miter_Limit_Of (R : Value_Ref) return Miter_Limit_Value is
     (Miter_Limit_Value (Float_Of (R)));
   function Intern (V : Border_Collapse_Value) return Value_Ref is
     (Immediate (Border_Collapse_Value'Pos (V)));
   function Border_Collapse_Of (R : Value_Ref) return Border_Collapse_Value is
     (Border_Collapse_Value'Val (Payload (R)));
   function Intern (V : Caption_Side_Value) return Value_Ref is
     (Immediate (Caption_Side_Value'Pos (V)));
   function Intern (V : Overflow_Wrap_Value) return Value_Ref is
     (Immediate (Overflow_Wrap_Value'Pos (V)));
   function Caption_Side_Of (R : Value_Ref) return Caption_Side_Value is
     (Caption_Side_Value'Val (Payload (R)));
   function Overflow_Wrap_Of (R : Value_Ref) return Overflow_Wrap_Value is
     (Overflow_Wrap_Value'Val (Payload (R)));
   function Intern (V : Box_Sizing_Value) return Value_Ref is
     (Immediate (Box_Sizing_Value'Pos (V)));
   function Box_Sizing_Of (R : Value_Ref) return Box_Sizing_Value is
     (Box_Sizing_Value'Val (Payload (R)));

   --  auto is 0 and a level L from 0 below Integer'Last is L + 1 in the
   --  reference; the store answers for the rest.
   function Intern (V : Z_Index_Value) return Value_Ref is
     (if V = Auto_Z_Index then Immediate (0)
      elsif V in 0 .. Z_Index_Value'Last - 1 then Immediate (Natural (V) + 1)
      else Store_Z_Index (V, Scope_Values));
   function Z_Index_Of (R : Value_Ref) return Z_Index_Value is
     (if Is_Stored (R) then Ref_Z_Index (R)
      elsif Payload (R) = 0 then Auto_Z_Index
      else Z_Index_Value (Payload (R) - 1));

   ---------------------------------------------------------------------
   --  What a slot carries where a chain step carries the whole group:
   --  one margin side, one border-style edge, one placement line.
   ---------------------------------------------------------------------

   function Intern (V : Margin_Value) return Value_Ref is
     (Store_Margin (V, Scope_Values));
   function Margin_Of (R : Value_Ref) return Margin_Value is
     (Ref_Margin (R));

   function Intern (V : Border_Style_Kind) return Value_Ref is
     (Immediate (Border_Style_Kind'Pos (V)));
   function Edge_Style_Of (R : Value_Ref) return Border_Style_Kind is
     (Border_Style_Kind'Val (Payload (R)));

   -------------------------------------------------
   -- Grid tracks
   -------------------------------------------------

   function Track_List
     (Tracks : Grid_Track_Array;
      Names  : Grid_Line_Names_Value := No_Line_Names;
      Repeat : Auto_Repeat           := (Kind => No_Auto_Repeat)) return Grid_Track_List is
   begin
      return List : Grid_Track_List do
         List.Count := Tracks'Length;
         List.Names := Names;
         List.Repeat := Repeat;
         List.Tracks (1 .. List.Count) := Tracks;
      end return;
   end Track_List;

   --  An id is what a stored reference carries: an index or a local id.
   --  A list an arena refuses is none.
   function Tracks_Id (List : Grid_Track_List) return Grid_Tracks_Id is
   begin
      if List = Default_Grid_Track_List then
         return No_Grid_Tracks;
      end if;
      declare
         Id : constant Natural := Payload (Store_Tracks (List, Scope_Values));
      begin
         return (if Arenas.Is_Local_Id (Id) and then Arenas.Local_Index (Id) = 0
                 then No_Grid_Tracks else Grid_Tracks_Id (Id));
      end;
   end Tracks_Id;

   function Tracks_Of (Id : Grid_Tracks_Id) return Grid_Track_List is
     (if Id = No_Grid_Tracks then Default_Grid_Track_List
      else Read_Tracks (Natural (Id)));

   function Intern (V : Grid_Tracks_Id) return Value_Ref is
     (if V = No_Grid_Tracks then No_Value_Ref else Stored (Positive (V)));
   function Tracks_Id_Of (R : Value_Ref) return Grid_Tracks_Id is
     (Grid_Tracks_Id (Payload (R)));

   function Intern (V : Grid_Auto_Flow_Value) return Value_Ref is
     (Immediate (Grid_Auto_Flow_Value'Pos (V)));
   function Grid_Auto_Flow_Of (R : Value_Ref) return Grid_Auto_Flow_Value is
     (Grid_Auto_Flow_Value'Val (Payload (R)));

   --  A line without a name and with a number within Inline_Line_Number
   --  sits in the reference: the number offset by Line_Offset, Span the
   --  bit above it.
   Line_Offset   : constant := Inline_Line_Number + 1;
   Line_Span_Bit : constant := 2 * Line_Offset;

   function Is_Inline (V : Grid_Line_Value) return Boolean is
     (V.Name = No_CSS_Text and then abs (Long_Long_Integer (V.Number)) <= Inline_Line_Number);

   --  Where a line that is not inline goes: an arena's, or the global
   --  store.
   function Line_Place (V : Grid_Line_Value) return Value_Arena is
     (Place (Home (V), Scope_Values));

   function Line_Fits (V : Grid_Line_Value) return Boolean is
     (Is_Inline (V)
      or else (if Line_Place (V) in Arena_Number
               then Arenas.Is_Open (Line_Place (V))
                 and then (Set_Of (Line_Place (V)) = null
                           or else Grid_Line_Values.Find
                                     (Set_Of (Line_Place (V)).Grid_Lines, V) > 0
                           or else Grid_Line_Values.Count
                                     (Set_Of (Line_Place (V)).Grid_Lines)
                                   < Arenas.Max_Arena_Values)
               else Grid_Line_Values.Find (Global.Grid_Lines, V) > 0
                 or else Grid_Line_Values.Count (Global.Grid_Lines)
                           < Max_Grid_Line_Values));

   function Intern (V : Grid_Line_Value) return Value_Ref is
   begin
      if Is_Inline (V) then
         return Immediate
           (V.Number + Line_Offset + (if V.Span then Line_Span_Bit else 0));
      elsif Line_Place (V) in Arena_Number then
         return Stored
           (Arenas.Local_Id (Line_Place (V), Local_Grid_Line (V, Line_Place (V))));
      elsif Grid_Line_Values.Find (Global.Grid_Lines, V) > 0
        or else Grid_Line_Values.Count (Global.Grid_Lines) < Max_Grid_Line_Values
      then
         return Stored
           (Grid_Line_Values.Intern (Global.Grid_Lines, V, Global_Values));
      end if;
      if not Line_Values_Full_Reported then
         Line_Values_Full_Reported := True;
         Adi.Log.Warning
           ("CSS grid-line store holds" & Natural'Image (Max_Grid_Line_Values)
            & " lines; a new one is dropped and reads as auto");
      end if;
      Grid_Line_Values.Trace (V, 0);
      return Intern (Auto_Grid_Line);
   end Intern;

   function Grid_Line_Of (R : Value_Ref) return Grid_Line_Value is
   begin
      if Is_Stored (R) then
         return Ref_Grid_Line (R);
      end if;
      declare
         P : constant Natural := Payload (R);
      begin
         return (Number => (P mod Line_Span_Bit) - Line_Offset,
                 Name   => No_CSS_Text,
                 Span   => P >= Line_Span_Bit);
      end;
   end Grid_Line_Of;

   -------------------------------------------------
   -- Folding a named property into a rule set
   -------------------------------------------------

   procedure Set_Overflow_Shorthand
     (S : in out Style_Rules; V : Overflow_Value) is
   begin
      S.Overflow_X := Set_Overflow_X (V);
      S.Overflow_Y := Set_Overflow_Y (V);
   end Set_Overflow_Shorthand;

   procedure Apply_Property
     (S : in out Style_Rules; P : CSS_Property; R : Value_Ref) is
   begin
      case P is
         when Prop_Color =>
            S.Color := Set (Color_Of (R));
         when Prop_Background_Color =>
            S.Background_Color := Set_Bg (Color_Of (R));
         when Prop_Border_Radius =>
            S.Border_Radius := Set (Border_Radius_Of (R));
         when Prop_Border_Width =>
            S.Border_Width := Set (Border_Width_Of (R));
         when Prop_Border_Color =>
            S.Border_Color := Set (Border_Color_Of (R));
         when Prop_Border_Style =>
            S.Border_Style := Set (Border_Style_Of (R));
         when Prop_Outline_Width =>
            S.Outline_Width := Set_Outline_Width (Length_Of (R));
         when Prop_Outline_Color =>
            S.Outline_Color := Set_Outline_Color (Color_Of (R));
         when Prop_Outline_Offset =>
            S.Outline_Offset := Set_Outline_Offset (Length_Of (R));
         when Prop_Padding =>
            S.Padding := Set (Box_Of (R));
         when Prop_Margin =>
            S.Margin := Set_Margin (Box_Of (R));
         when Prop_Width =>
            S.Width := Set (Size_Of (R));
         when Prop_Height =>
            S.Height := Set (Size_Of (R));
         when Prop_Min_Width =>
            S.Min_Width := Set (Size_Of (R));
         when Prop_Max_Width =>
            S.Max_Width := Set (Size_Of (R));
         when Prop_Min_Height =>
            S.Min_Height := Set (Size_Of (R));
         when Prop_Max_Height =>
            S.Max_Height := Set (Size_Of (R));
         when Prop_Box_Sizing =>
            S.Box_Sizing := Set (Box_Sizing_Of (R));
         when Prop_Font_Size =>
            S.Font_Size := Set_Font (Length_Of (R));
         when Prop_Font_Weight =>
            S.Font_Weight := Set (Font_Weight_Of (R));
         when Prop_Text_Align =>
            S.Text_Align := Set (Text_Align_Of (R));
         when Prop_Text_Wrap_Mode =>
            S.Text_Wrap_Mode := Set (Text_Wrap_Mode_Of (R));
         when Prop_Display =>
            S.Display := Set (Display_Of (R));
         when Prop_Overflow_X =>
            S.Overflow_X := Set (Overflow_Of (R));
         when Prop_Overflow_Y =>
            S.Overflow_Y := Set (Overflow_Of (R));
         --  A Style_Rules holds none.
         when Prop_Transform | Prop_Overflow_Wrap =>
            null;
         when Prop_Opacity =>
            S.Opacity := Set (Opacity_Of (R));
         when Prop_Cursor =>
            S.Cursor := Set (Cursor_Of (R));
         when Prop_Box_Shadow =>
            S.Box_Shadow := Set (Box_Shadow_Of (R));
         when Prop_Flex_Direction =>
            S.Flex_Direction := Set (Flex_Direction_Of (R));
         when Prop_Justify_Content =>
            S.Justify_Content := Set (Justify_Content_Of (R));
         when Prop_Align_Items =>
            S.Align_Items := Set (Align_Items_Of (R));
         when Prop_Gap =>
            --  One field carries both axes, so a value naming one axis
            --  overlays it and leaves the other as it was, and a value
            --  naming both replaces it. Adi.CSS_Parser reads row-gap and
            --  column-gap the same way, so a chain and a sheet agree.
            S.Gap :=
              (if Opt_Gap.Is_Set (S.Gap)
               then Set (Overlay (S.Gap.Value, Gap_Of (R)))
               else Set (Gap_Of (R)));
         when Prop_Flex_Grow =>
            S.Flex_Grow := Set (Flex_Grow_Of (R));
         when Prop_Flex_Shrink =>
            S.Flex_Shrink := Set (Flex_Shrink_Of (R));
         when Prop_Transition =>
            S.Transition := Set (Transition_Of (R));
         when Prop_Background_Image =>
            S.Background_Image := Set_Bg_Image (Background_Image_Of (R));
         when Prop_Outline_Style =>
            S.Outline_Style := Set (Outline_Style_Of (R));
         when Prop_Font_Family =>
            S.Font_Family := Opt_Font.Val (Font_Family_Of (R));
         when Prop_Font_Style =>
            S.Font_Style := Set (Font_Style_Of (R));
         when Prop_Vertical_Align =>
            S.Vertical_Align := Set (Vertical_Align_Of (R));
         when Prop_Text_Decoration =>
            S.Text_Decoration := Set (Text_Decoration_Of (R));
         when Prop_List_Style_Type =>
            S.List_Style_Type := Set (List_Style_Type_Of (R));
         when Prop_List_Style_Image =>
            S.List_Style_Image := Set (List_Style_Image_Of (R));
         when Prop_List_Style_Position =>
            S.List_Style_Position := Set (List_Style_Position_Of (R));
         when Prop_White_Space =>
            S.White_Space := Set (White_Space_Of (R));
         when Prop_Direction =>
            S.Direction := Set (Direction_Of (R));
         when Prop_Unicode_Bidi =>
            S.Unicode_Bidi := Set (Unicode_Bidi_Of (R));
         when Prop_Text_Overflow =>
            S.Text_Overflow := Set (Text_Overflow_Of (R));
         when Prop_Line_Height =>
            S.Line_Height := Set (Line_Height_Of (R));
         when Prop_Position =>
            S.Position := Set (Position_Of (R));
         when Prop_Visibility =>
            S.Visibility := Set (Visibility_Of (R));
         when Prop_Float =>
            S.Float_Mode := Set (Float_Kind_Of (R));
         when Prop_Clear =>
            S.Clear_Mode := Set (Clear_Of (R));
         when Prop_Content =>
            S.Content := Set (Content_Of (R));
         when Prop_Mask_Image =>
            S.Mask_Image := Set_Bg_Image (Background_Image_Of (R));
         when Prop_Mask_Size =>
            S.Mask_Size := Set (Mask_Size_Of (R));
         when Prop_Mask_Position =>
            S.Mask_Position := Set_Mask_Position (Object_Position_Of (R));
         when Prop_Top =>
            S.Top := Set_Top (Inset_Of (R));
         when Prop_Right =>
            S.Right := Set_Right (Inset_Of (R));
         when Prop_Bottom =>
            S.Bottom := Set_Bottom (Inset_Of (R));
         when Prop_Left =>
            S.Left := Set_Left (Inset_Of (R));
         when Prop_Object_Fit =>
            S.Object_Fit := Set (Object_Fit_Of (R));
         when Prop_Object_Position =>
            S.Object_Position := Set (Object_Position_Of (R));
         when Prop_Flex_Wrap =>
            S.Flex_Wrap := Set (Flex_Wrap_Of (R));
         when Prop_Align_Content =>
            S.Align_Content := Set (Align_Content_Of (R));
         when Prop_Justify_Items =>
            S.Justify_Items := Set_Justify_Items (Justify_Of (R));
         when Prop_Justify_Self =>
            S.Justify_Self := Set_Justify_Self (Justify_Of (R));
         when Prop_Align_Self =>
            S.Align_Self := Set (Align_Self_Of (R));
         when Prop_Flex_Basis =>
            S.Flex_Basis := Set (Flex_Basis_Of (R));
         when Prop_Order =>
            S.Order := Set (Order_Of (R));
         when Prop_Grid_Columns =>
            S.Grid_Columns := Set (Grid_Columns_Of (R));
         when Prop_Grid_Rows =>
            S.Grid_Rows := Set (Grid_Rows_Of (R));
         when Prop_Grid_Template_Areas =>
            S.Grid_Template_Areas := Set (Grid_Areas_Of (R));
         when Prop_Grid_Auto_Columns =>
            S.Grid_Auto_Columns := Set (Tracks_Id_Of (R));
         when Prop_Grid_Auto_Rows =>
            S.Grid_Auto_Rows := Set (Tracks_Id_Of (R));
         when Prop_Grid_Auto_Flow =>
            S.Grid_Auto_Flow := Set (Grid_Auto_Flow_Of (R));
         when Prop_Grid_Column =>
            S.Grid_Column := Set (Grid_Column_Of (R));
         when Prop_Grid_Row =>
            S.Grid_Row := Set (Grid_Row_Of (R));
         when Prop_Grid_Column_Span =>
            S.Grid_Column_Span := Set (Grid_Column_Span_Of (R));
         when Prop_Grid_Row_Span =>
            S.Grid_Row_Span := Set (Grid_Row_Span_Of (R));
         --  The area its four lines name, which is what grid-area with
         --  one name sets (CSS Grid 8.4).
         when Prop_Grid_Area =>
            S.Grid_Lines := Set (Grid_Lines (Area_Lines (Grid_Area_Of (R))));
         when Prop_Overflow =>
            --  The shorthand owns no field and is both axes, so one
            --  slot naming it moves both together.
            Set_Overflow_Shorthand (S, Overflow_Of (R));
         when Prop_Fill =>
            S.Fill := Set_Fill (Paint_Id_Of (R));
         when Prop_Stroke =>
            S.Stroke := Set_Stroke (Paint_Id_Of (R));
         when Prop_Stroke_Width =>
            S.Stroke_Width := Set_Stroke_Width (Length_Of (R));
         when Prop_Fill_Opacity =>
            S.Fill_Opacity := Set_Fill_Opacity (Opacity_Of (R));
         when Prop_Stroke_Opacity =>
            S.Stroke_Opacity := Set_Stroke_Opacity (Opacity_Of (R));
         when Prop_Fill_Rule =>
            S.Fill_Rule := Set (Fill_Rule_Of (R));
         when Prop_Stroke_Linecap =>
            S.Stroke_Linecap := Set (Stroke_Linecap_Of (R));
         when Prop_Stroke_Linejoin =>
            S.Stroke_Linejoin := Set (Stroke_Linejoin_Of (R));
         when Prop_Stroke_Dasharray =>
            S.Stroke_Dasharray := Set_Stroke_Dasharray (Dash_Array_Of (R));
         when Prop_Stroke_Dashoffset =>
            S.Stroke_Dashoffset := Set_Stroke_Dashoffset (Length_Of (R));
         when Prop_Stroke_Miterlimit =>
            S.Stroke_Miterlimit := Set_Stroke_Miterlimit (Miter_Limit_Of (R));
         when Prop_Border_Collapse =>
            S.Border_Collapse := Set (Border_Collapse_Of (R));
         when Prop_Border_Spacing =>
            S.Border_Spacing := Set_Border_Spacing (Dash_Array_Of (R));
         when Prop_Caption_Side =>
            S.Caption_Side := Set (Caption_Side_Of (R));
         when Prop_Z_Index =>
            S.Z_Index := Set (Z_Index_Of (R));
      end case;
   end Apply_Property;

   procedure Clear_Property (S : in out Style_Rules; P : CSS_Property) is
   begin
      case P is
         when Prop_Color            => S.Color := Opt_Text_Color.Cleared;
         when Prop_Background_Color => S.Background_Color := No_Bg_Color;
         when Prop_Border_Radius    => S.Border_Radius := No_Radius;
         when Prop_Border_Width     => S.Border_Width := No_Border_Width;
         when Prop_Border_Color     => S.Border_Color := No_Border_Color;
         when Prop_Border_Style     => S.Border_Style := No_Border_Style;
         when Prop_Outline_Width  => S.Outline_Width := Opt_Outline_Width.Cleared;
         when Prop_Outline_Color  => S.Outline_Color := Opt_Outline_Color.Cleared;
         when Prop_Outline_Offset =>
            S.Outline_Offset := Opt_Outline_Offset.Cleared;
         when Prop_Padding          => S.Padding := No_Box;
         when Prop_Margin           => S.Margin := No_Margin;
         when Prop_Width            => S.Width := Opt_Size.Cleared;
         when Prop_Height           => S.Height := Opt_Size.Cleared;
         when Prop_Min_Width        => S.Min_Width := Opt_Size.Cleared;
         when Prop_Max_Width        => S.Max_Width := Opt_Size.Cleared;
         when Prop_Min_Height       => S.Min_Height := Opt_Size.Cleared;
         when Prop_Max_Height       => S.Max_Height := Opt_Size.Cleared;
         when Prop_Box_Sizing       => S.Box_Sizing := Opt_Box_Sizing.Cleared;
         when Prop_Font_Size        => S.Font_Size := Opt_Font_Size.Cleared;
         when Prop_Font_Weight      => S.Font_Weight := Opt_Font_Weight.Cleared;
         when Prop_Text_Align       => S.Text_Align := Opt_Text_Align.Cleared;
         when Prop_Text_Wrap_Mode =>
            S.Text_Wrap_Mode := Opt_Text_Wrap_Mode.Cleared;
         when Prop_Display          => S.Display := Opt_Display.Cleared;
         when Prop_Overflow_X       => S.Overflow_X := Opt_Overflow.Cleared;
         when Prop_Overflow_Y       => S.Overflow_Y := Opt_Overflow.Cleared;
         when Prop_Opacity          => S.Opacity := Opt_Opacity.Cleared;
         when Prop_Transform | Prop_Overflow_Wrap => null;
         when Prop_Cursor           => S.Cursor := Opt_Cursor.Cleared;
         when Prop_Box_Shadow       => S.Box_Shadow := Opt_Box_Shadow.Cleared;
         when Prop_Flex_Direction   => S.Flex_Direction := Opt_Flex_Dir.Cleared;
         when Prop_Justify_Content  => S.Justify_Content := Opt_Justify.Cleared;
         when Prop_Align_Items      => S.Align_Items := Opt_Align_Items.Cleared;
         when Prop_Gap              => S.Gap := Opt_Gap.Cleared;
         when Prop_Flex_Grow        => S.Flex_Grow := Opt_Flex_Grow.Cleared;
         when Prop_Flex_Shrink      => S.Flex_Shrink := Opt_Flex_Shrink.Cleared;
         when Prop_Transition       => S.Transition := Opt_Transition.Cleared;
         when Prop_Background_Image => S.Background_Image := No_Bg_Image;
         when Prop_Outline_Style =>
            S.Outline_Style := Opt_Outline_Style.Cleared;
         when Prop_Font_Family      => S.Font_Family := Opt_Font.Cleared;
         when Prop_Font_Style       => S.Font_Style := Opt_Font_Style.Cleared;
         when Prop_Vertical_Align =>
            S.Vertical_Align := Opt_Vertical_Align.Cleared;
         when Prop_Text_Decoration =>
            S.Text_Decoration := Opt_Text_Decoration.Cleared;
         when Prop_List_Style_Type =>
            S.List_Style_Type := Opt_List_Style_Type.Cleared;
         when Prop_List_Style_Image =>
            S.List_Style_Image := Opt_List_Style_Image.Cleared;
         when Prop_List_Style_Position =>
            S.List_Style_Position := Opt_List_Style_Position.Cleared;
         when Prop_White_Space =>
            S.White_Space := Opt_White_Space.Cleared;
         when Prop_Direction =>
            S.Direction := Opt_Direction.Cleared;
         when Prop_Unicode_Bidi =>
            S.Unicode_Bidi := Opt_Unicode_Bidi.Cleared;
         when Prop_Text_Overflow =>
            S.Text_Overflow := Opt_Text_Overflow.Cleared;
         when Prop_Line_Height =>
            S.Line_Height := Opt_Line_Height.Cleared;
         when Prop_Position         => S.Position := Opt_Position.Cleared;
         when Prop_Visibility       => S.Visibility := Opt_Visibility.Cleared;
         when Prop_Float            => S.Float_Mode := Opt_Float.Cleared;
         when Prop_Clear            => S.Clear_Mode := Opt_Clear.Cleared;
         when Prop_Content          => S.Content := Opt_Content.Cleared;
         when Prop_Mask_Image       => S.Mask_Image := Opt_Bg_Image.Cleared;
         when Prop_Mask_Size        => S.Mask_Size := Opt_Mask_Size.Cleared;
         when Prop_Mask_Position    => S.Mask_Position := Opt_Mask_Pos.Cleared;
         when Prop_Top              => S.Top := Opt_Top.Cleared;
         when Prop_Right            => S.Right := Opt_Right.Cleared;
         when Prop_Bottom           => S.Bottom := Opt_Bottom.Cleared;
         when Prop_Left             => S.Left := Opt_Left.Cleared;
         when Prop_Object_Fit       => S.Object_Fit := Opt_Object_Fit.Cleared;
         when Prop_Object_Position =>
            S.Object_Position := Opt_Object_Pos.Cleared;
         when Prop_Flex_Wrap        => S.Flex_Wrap := Opt_Flex_Wrap.Cleared;
         when Prop_Align_Content =>
            S.Align_Content := Opt_Align_Content.Cleared;
         when Prop_Justify_Items    => S.Justify_Items := Opt_Justify_Items.Cleared;
         when Prop_Justify_Self     => S.Justify_Self := Opt_Justify_Self.Cleared;
         when Prop_Align_Self       => S.Align_Self := Opt_Align_Self.Cleared;
         when Prop_Flex_Basis       => S.Flex_Basis := Opt_Flex_Basis.Cleared;
         when Prop_Order            => S.Order := Opt_Order.Cleared;
         --  The property owns a count and a track list, so clearing it
         --  reaches both. The per-part form below names one at a time.
         when Prop_Grid_Columns     =>
            S.Grid_Columns := Opt_Grid_Cols.Cleared;
            S.Grid_Column_Tracks := Opt_Grid_Tracks.Cleared;
         when Prop_Grid_Rows        =>
            S.Grid_Rows := Opt_Grid_Rows.Cleared;
            S.Grid_Row_Tracks := Opt_Grid_Tracks.Cleared;
         when Prop_Grid_Template_Areas =>
            S.Grid_Template_Areas := Opt_Grid_Areas.Cleared;
         when Prop_Grid_Auto_Columns => S.Grid_Auto_Columns := Opt_Grid_Tracks.Cleared;
         when Prop_Grid_Auto_Rows    => S.Grid_Auto_Rows := Opt_Grid_Tracks.Cleared;
         when Prop_Grid_Auto_Flow    => S.Grid_Auto_Flow := Opt_Grid_Flow.Cleared;
         when Prop_Grid_Column   => S.Grid_Column := Opt_Grid_Column.Cleared;
         when Prop_Grid_Row      => S.Grid_Row := Opt_Grid_Row.Cleared;
         when Prop_Grid_Column_Span =>
            S.Grid_Column_Span := Opt_Grid_Col_Span.Cleared;
         when Prop_Grid_Row_Span =>
            S.Grid_Row_Span := Opt_Grid_Row_Span.Cleared;
         --  Each line is cleared on its own, which Slots_Of carries as a
         --  part.
         when Prop_Grid_Area =>
            S.Grid_Lines :=
              Set (Grid_Lines ([others => (State => Line_Cleared, others => <>)]));
         when Prop_Overflow =>
            S.Overflow_X := Opt_Overflow.Cleared;
            S.Overflow_Y := Opt_Overflow.Cleared;
         when Prop_Fill =>
            S.Fill := Opt_Fill.Cleared;
         when Prop_Stroke =>
            S.Stroke := Opt_Stroke.Cleared;
         when Prop_Stroke_Width =>
            S.Stroke_Width := Opt_Stroke_Width.Cleared;
         when Prop_Fill_Opacity =>
            S.Fill_Opacity := Opt_Fill_Opacity.Cleared;
         when Prop_Stroke_Opacity =>
            S.Stroke_Opacity := Opt_Stroke_Opacity.Cleared;
         when Prop_Fill_Rule =>
            S.Fill_Rule := Opt_Fill_Rule.Cleared;
         when Prop_Stroke_Linecap =>
            S.Stroke_Linecap := Opt_Stroke_Linecap.Cleared;
         when Prop_Stroke_Linejoin =>
            S.Stroke_Linejoin := Opt_Stroke_Linejoin.Cleared;
         when Prop_Stroke_Dasharray =>
            S.Stroke_Dasharray := Opt_Stroke_Dasharray.Cleared;
         when Prop_Stroke_Dashoffset =>
            S.Stroke_Dashoffset := Opt_Stroke_Dashoffset.Cleared;
         when Prop_Stroke_Miterlimit =>
            S.Stroke_Miterlimit := Opt_Stroke_Miterlimit.Cleared;
         when Prop_Border_Collapse =>
            S.Border_Collapse := Opt_Border_Collapse.Cleared;
         when Prop_Border_Spacing =>
            S.Border_Spacing := Opt_Border_Spacing.Cleared;
         when Prop_Caption_Side =>
            S.Caption_Side := Opt_Caption_Side.Cleared;
         when Prop_Z_Index =>
            S.Z_Index := Opt_Z_Index.Cleared;
      end case;
   end Clear_Property;

   --  One line of S's four, the others as S holds them.
   procedure Set_Line
     (S : in out Style_Rules; E : Grid_Line_Edge; Line : Grid_Line_Entry)
   is
      Lines : Grid_Line_Set :=
        (if Opt_Grid_Lines.Is_Set (S.Grid_Lines)
         then Lines_Of (S.Grid_Lines.Value) else Unnamed_Lines);
   begin
      Lines (E) := Line;
      S.Grid_Lines := Set (Grid_Lines (Lines));
   end Set_Line;

   --  The properties whose values cascade one at a time, each
   --  reading Part as the edge, corner, axis or line it names. A rule naming
   --  border-top-width leaves the other three edges to the cascade,
   --  which is what separates the longhand from the shorthand.
   procedure Apply_Property
     (S : in out Style_Rules; P : CSS_Property; Part : Slot_Part;
      R : Value_Ref) is
   begin
      case P is
         when Prop_Border_Radius =>
            S.Border_Radius (Corner'Val (Natural (Part))) :=
              Opt_Length.Val (Length_Of (R));
         when Prop_Border_Width =>
            S.Border_Width (Edge'Val (Natural (Part))) :=
              Opt_Length.Val (Length_Of (R));
         when Prop_Padding =>
            S.Padding (Edge'Val (Natural (Part))) :=
              Opt_Length.Val (Length_Of (R));
         when Prop_Border_Color =>
            S.Border_Color (Edge'Val (Natural (Part))) :=
              Opt_Edge_Color.Val (Color_Of (R));
         when Prop_Border_Style =>
            S.Border_Style (Edge'Val (Natural (Part))) :=
              Opt_Edge_Style.Val (Edge_Style_Of (R));
         when Prop_Margin =>
            S.Margin (Edge'Val (Natural (Part))) :=
              Opt_Margin.Val (Margin_Of (R));

         --  Two axes over one field, so an axis set folds onto what an
         --  earlier one left.
         when Prop_Gap =>
            declare
               Axis : constant Gap_Value :=
                 (if Part = Gap_Row_Part
                  then Gap_Row (Length_Of (R))
                  else Gap_Column (Length_Of (R)));
            begin
               S.Gap := (if Opt_Gap.Is_Set (S.Gap)
                         then Set (Overlay (S.Gap.Value, Axis))
                         else Set (Axis));
            end;

         --  A template's track list has no CSS_Property literal: it is
         --  the second part of grid-template-columns or -rows and
         --  cascades beside the count.
         when Prop_Grid_Columns =>
            if Part = Tracks_Part then
               S.Grid_Column_Tracks := Set (Tracks_Id_Of (R));
            else
               S.Grid_Columns := Set (Grid_Columns_Of (R));
            end if;

         when Prop_Grid_Rows =>
            if Part = Tracks_Part then
               S.Grid_Row_Tracks := Set (Tracks_Id_Of (R));
            else
               S.Grid_Rows := Set (Grid_Rows_Of (R));
            end if;

         --  Four lines over one field, so a line set folds onto what
         --  the others left.
         when Prop_Grid_Area =>
            Set_Line (S, Grid_Line_Edge'Val (Natural (Part)),
                      (Line_Named, Grid_Line_Of (R)));

         when Prop_Overflow =>
            null;

         when others =>
            Apply_Property (S, P, R);
      end case;
   end Apply_Property;

   procedure Clear_Property
     (S : in out Style_Rules; P : CSS_Property; Part : Slot_Part) is
   begin
      case P is
         when Prop_Border_Radius =>
            S.Border_Radius (Corner'Val (Natural (Part))) :=
              Opt_Length.Cleared;
         when Prop_Border_Width =>
            S.Border_Width (Edge'Val (Natural (Part))) := Opt_Length.Cleared;
         when Prop_Padding =>
            S.Padding (Edge'Val (Natural (Part))) := Opt_Length.Cleared;
         when Prop_Border_Color =>
            S.Border_Color (Edge'Val (Natural (Part))) :=
              Opt_Edge_Color.Cleared;
         when Prop_Border_Style =>
            S.Border_Style (Edge'Val (Natural (Part))) :=
              Opt_Edge_Style.Cleared;
         when Prop_Margin =>
            S.Margin (Edge'Val (Natural (Part))) := Opt_Margin.Cleared;

         --  The field carries named-or-not per axis rather than
         --  cleared per axis, so a list holding one axis set and the
         --  other cleared has no Opt_Gap to land in. A cleared axis
         --  answers only where no axis is set, so the pair collapses to
         --  the axis that is set and the cleared one reads as unnamed.
         --
         --  Unnamed and cleared resolve alike here, both to
         --  Default_Gap's zero, which is what makes the collapse sound
         --  rather than merely lossless-looking. Two things hold that:
         --  Default_Gap is zero on both axes, and Get_Row_Gap /
         --  Get_Column_Gap read the axis rather than Has_Row /
         --  Has_Column. style_handle_test pins the pair, so making
         --  either of those axis-aware meets a failing test rather than
         --  a silent wrong gap.
         when Prop_Gap =>
            if not Opt_Gap.Is_Set (S.Gap) then
               S.Gap := Opt_Gap.Cleared;
            end if;

         when Prop_Grid_Columns =>
            if Part = Tracks_Part then
               S.Grid_Column_Tracks := Opt_Grid_Tracks.Cleared;
            else
               S.Grid_Columns := Opt_Grid_Cols.Cleared;
            end if;

         when Prop_Grid_Rows =>
            if Part = Tracks_Part then
               S.Grid_Row_Tracks := Opt_Grid_Tracks.Cleared;
            else
               S.Grid_Rows := Opt_Grid_Rows.Cleared;
            end if;

         when Prop_Grid_Area =>
            Set_Line (S, Grid_Line_Edge'Val (Natural (Part)),
                      (State => Line_Cleared, others => <>));

         when Prop_Overflow =>
            null;

         when others =>
            Clear_Property (S, P);
      end case;
   end Clear_Property;

   -------------------------------------------------
   -- A rule set as a slot list
   -------------------------------------------------

   --  Ordered by property and then by part, which is the order
   --  Slots_Of writes and every walk below relies on.
   function Precedes (A, B : Prop_Slot) return Boolean is
     (if A.Prop /= B.Prop then A.Prop < B.Prop else A.Part < B.Part);

   --  Max_Rule_Slots is the values the whole vocabulary cascades, which
   --  is what makes the list long enough for any rule set: the arms
   --  below emit at most one slot per key, and a merge or an
   --  inheritance pass answers with the union of two such lists, so
   --  nothing composes past it. A sum over a table here would not fold
   --  at compile time, so what holds the figure is
   --  style_property_table_test, which measures it through Slots_Of on
   --  a rule set naming every property.

   function Slot_Count (L : Rule_Slots) return Natural is (L.Count);

   function Slot_Property (L : Rule_Slots; I : Positive) return CSS_Property is
     (L.Items (I).Prop);

   function Slot_Part_Of (L : Rule_Slots; I : Positive) return Slot_Part is
     (L.Items (I).Part);

   ---------------------------------------------------------------------
   --  Style_Rules to slots
   ---------------------------------------------------------------------

   function Slots_Of (S : Style_Rules) return Rule_Slots is
      L : Rule_Slots;

      procedure Emit (P : CSS_Property; Part : Slot_Part; R : Value_Ref);
      procedure Wipe (P : CSS_Property; Part : Slot_Part);

      procedure Emit (P : CSS_Property; Part : Slot_Part; R : Value_Ref) is
      begin
         L.Count := L.Count + 1;
         L.Items (L.Count) := (P, Part, Set_Value, R);
      end Emit;

      procedure Wipe (P : CSS_Property; Part : Slot_Part) is
      begin
         L.Count := L.Count + 1;
         L.Items (L.Count) := (P, Part, Clear_Value, No_Value_Ref);
      end Wipe;
   begin
      for P in CSS_Property loop
         case P is
            --  The six groups, each value cascading on its own.
            when Prop_Border_Radius =>
               for C in Corner loop
                  if Opt_Length.Is_Set (S.Border_Radius (C)) then
                     Emit (P, Slot_Part (Corner'Pos (C)),
                           Intern (S.Border_Radius (C).Value));
                  elsif Opt_Length.Is_None (S.Border_Radius (C)) then
                     Wipe (P, Slot_Part (Corner'Pos (C)));
                  end if;
               end loop;
            when Prop_Border_Width =>
               for E in Edge loop
                  if Opt_Length.Is_Set (S.Border_Width (E)) then
                     Emit (P, Slot_Part (Edge'Pos (E)),
                           Intern (S.Border_Width (E).Value));
                  elsif Opt_Length.Is_None (S.Border_Width (E)) then
                     Wipe (P, Slot_Part (Edge'Pos (E)));
                  end if;
               end loop;
            when Prop_Padding =>
               for E in Edge loop
                  if Opt_Length.Is_Set (S.Padding (E)) then
                     Emit (P, Slot_Part (Edge'Pos (E)),
                           Intern (S.Padding (E).Value));
                  elsif Opt_Length.Is_None (S.Padding (E)) then
                     Wipe (P, Slot_Part (Edge'Pos (E)));
                  end if;
               end loop;
            when Prop_Border_Color =>
               for E in Edge loop
                  if Opt_Edge_Color.Is_Set (S.Border_Color (E)) then
                     Emit (P, Slot_Part (Edge'Pos (E)),
                           Intern (S.Border_Color (E).Value));
                  elsif Opt_Edge_Color.Is_None (S.Border_Color (E)) then
                     Wipe (P, Slot_Part (Edge'Pos (E)));
                  end if;
               end loop;
            when Prop_Border_Style =>
               for E in Edge loop
                  if Opt_Edge_Style.Is_Set (S.Border_Style (E)) then
                     Emit (P, Slot_Part (Edge'Pos (E)),
                           Intern (S.Border_Style (E).Value));
                  elsif Opt_Edge_Style.Is_None (S.Border_Style (E)) then
                     Wipe (P, Slot_Part (Edge'Pos (E)));
                  end if;
               end loop;
            when Prop_Margin =>
               for E in Edge loop
                  if Opt_Margin.Is_Set (S.Margin (E)) then
                     Emit (P, Slot_Part (Edge'Pos (E)),
                           Intern (S.Margin (E).Value));
                  elsif Opt_Margin.Is_None (S.Margin (E)) then
                     Wipe (P, Slot_Part (Edge'Pos (E)));
                  end if;
               end loop;

            --  One field, two axes: a value naming one axis leaves the
            --  other to the cascade, which is a slot naming one part.
            when Prop_Gap =>
               if Opt_Gap.Is_Set (S.Gap) then
                  declare
                     G : Gap_Value renames S.Gap.Value;
                  begin
                     if G.Kind = Gap_Uniform then
                        Emit (P, Gap_Row_Part, Intern (G.All_Gap));
                        Emit (P, Gap_Column_Part, Intern (G.All_Gap));
                     else
                        if G.Has_Row then
                           Emit (P, Gap_Row_Part, Intern (G.Row_Gap));
                        end if;
                        if G.Has_Column then
                           Emit (P, Gap_Column_Part, Intern (G.Column_Gap));
                        end if;
                     end if;
                  end;
               elsif Opt_Gap.Is_None (S.Gap) then
                  --  A cleared axis is not a slot this list can carry.
                  --  Opt_Gap is named-or-not for the pair, so writing
                  --  one back into the record clears the other with it,
                  --  and the round trip answers two keys where the list
                  --  carried one. Cleared and zero are the same value
                  --  here -- Default_Gap is zero on both axes, and
                  --  Resolve reads the axis rather than Has_Row /
                  --  Has_Column -- so the list names the value, which
                  --  it does carry per axis. Clearing the property and
                  --  clearing its two axes therefore come to one rule
                  --  set, as they do for every other group.
                  Emit (P, Gap_Row_Part, Intern (Zero_Length));
                  Emit (P, Gap_Column_Part, Intern (Zero_Length));
               end if;

            --  A template's track list is the second part of
            --  grid-template-columns or -rows, beside the count.
            when Prop_Grid_Columns =>
               if Opt_Grid_Cols.Is_Set (S.Grid_Columns) then
                  Emit (P, First_Part, Intern (S.Grid_Columns.Value));
               elsif Opt_Grid_Cols.Is_None (S.Grid_Columns) then
                  Wipe (P, First_Part);
               end if;
               if Opt_Grid_Tracks.Is_Set (S.Grid_Column_Tracks) then
                  Emit (P, Tracks_Part, Intern (S.Grid_Column_Tracks.Value));
               elsif Opt_Grid_Tracks.Is_None (S.Grid_Column_Tracks) then
                  Wipe (P, Tracks_Part);
               end if;

            --  The shorthand owns no field: a rule set holds it as its
            --  two axes, and those are the slots it carries. Nor do
            --  transform and overflow-wrap, a document's alone.
            when Prop_Overflow | Prop_Transform | Prop_Overflow_Wrap =>
               null;

            when Prop_Color =>
               if Opt_Text_Color.Is_Set (S.Color) then
                  Emit (P, First_Part, Intern (S.Color.Value));
               elsif Opt_Text_Color.Is_None (S.Color) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Background_Color =>
               if Opt_Bg_Color.Is_Set (S.Background_Color) then
                  Emit (P, First_Part, Intern (S.Background_Color.Value));
               elsif Opt_Bg_Color.Is_None (S.Background_Color) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Background_Image =>
               if Opt_Bg_Image.Is_Set (S.Background_Image) then
                  Emit (P, First_Part, Intern (S.Background_Image.Value));
               elsif Opt_Bg_Image.Is_None (S.Background_Image) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Outline_Width =>
               if Opt_Outline_Width.Is_Set (S.Outline_Width) then
                  Emit (P, First_Part, Intern (S.Outline_Width.Value));
               elsif Opt_Outline_Width.Is_None (S.Outline_Width) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Outline_Color =>
               if Opt_Outline_Color.Is_Set (S.Outline_Color) then
                  Emit (P, First_Part, Intern (S.Outline_Color.Value));
               elsif Opt_Outline_Color.Is_None (S.Outline_Color) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Outline_Style =>
               if Opt_Outline_Style.Is_Set (S.Outline_Style) then
                  Emit (P, First_Part, Intern (S.Outline_Style.Value));
               elsif Opt_Outline_Style.Is_None (S.Outline_Style) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Outline_Offset =>
               if Opt_Outline_Offset.Is_Set (S.Outline_Offset) then
                  Emit (P, First_Part, Intern (S.Outline_Offset.Value));
               elsif Opt_Outline_Offset.Is_None (S.Outline_Offset) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Width =>
               if Opt_Size.Is_Set (S.Width) then
                  Emit (P, First_Part, Intern (S.Width.Value));
               elsif Opt_Size.Is_None (S.Width) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Height =>
               if Opt_Size.Is_Set (S.Height) then
                  Emit (P, First_Part, Intern (S.Height.Value));
               elsif Opt_Size.Is_None (S.Height) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Min_Width =>
               if Opt_Size.Is_Set (S.Min_Width) then
                  Emit (P, First_Part, Intern (S.Min_Width.Value));
               elsif Opt_Size.Is_None (S.Min_Width) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Max_Width =>
               if Opt_Size.Is_Set (S.Max_Width) then
                  Emit (P, First_Part, Intern (S.Max_Width.Value));
               elsif Opt_Size.Is_None (S.Max_Width) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Min_Height =>
               if Opt_Size.Is_Set (S.Min_Height) then
                  Emit (P, First_Part, Intern (S.Min_Height.Value));
               elsif Opt_Size.Is_None (S.Min_Height) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Max_Height =>
               if Opt_Size.Is_Set (S.Max_Height) then
                  Emit (P, First_Part, Intern (S.Max_Height.Value));
               elsif Opt_Size.Is_None (S.Max_Height) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Box_Sizing =>
               if Opt_Box_Sizing.Is_Set (S.Box_Sizing) then
                  Emit (P, First_Part, Intern (S.Box_Sizing.Value));
               elsif Opt_Box_Sizing.Is_None (S.Box_Sizing) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Font_Family =>
               if Opt_Font.Is_Set (S.Font_Family) then
                  Emit (P, First_Part, Intern (S.Font_Family.Value));
               elsif Opt_Font.Is_None (S.Font_Family) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Font_Size =>
               if Opt_Font_Size.Is_Set (S.Font_Size) then
                  Emit (P, First_Part, Intern (S.Font_Size.Value));
               elsif Opt_Font_Size.Is_None (S.Font_Size) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Font_Weight =>
               if Opt_Font_Weight.Is_Set (S.Font_Weight) then
                  Emit (P, First_Part, Intern (S.Font_Weight.Value));
               elsif Opt_Font_Weight.Is_None (S.Font_Weight) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Font_Style =>
               if Opt_Font_Style.Is_Set (S.Font_Style) then
                  Emit (P, First_Part, Intern (S.Font_Style.Value));
               elsif Opt_Font_Style.Is_None (S.Font_Style) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Text_Align =>
               if Opt_Text_Align.Is_Set (S.Text_Align) then
                  Emit (P, First_Part, Intern (S.Text_Align.Value));
               elsif Opt_Text_Align.Is_None (S.Text_Align) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Vertical_Align =>
               if Opt_Vertical_Align.Is_Set (S.Vertical_Align) then
                  Emit (P, First_Part, Intern (S.Vertical_Align.Value));
               elsif Opt_Vertical_Align.Is_None (S.Vertical_Align) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Text_Decoration =>
               if Opt_Text_Decoration.Is_Set (S.Text_Decoration) then
                  Emit (P, First_Part, Intern (S.Text_Decoration.Value));
               elsif Opt_Text_Decoration.Is_None (S.Text_Decoration) then
                  Wipe (P, First_Part);
               end if;
            when Prop_List_Style_Type =>
               if Opt_List_Style_Type.Is_Set (S.List_Style_Type) then
                  Emit (P, First_Part, Intern (S.List_Style_Type.Value));
               elsif Opt_List_Style_Type.Is_None (S.List_Style_Type) then
                  Wipe (P, First_Part);
               end if;
            when Prop_List_Style_Image =>
               if Opt_List_Style_Image.Is_Set (S.List_Style_Image) then
                  Emit (P, First_Part, Intern (S.List_Style_Image.Value));
               elsif Opt_List_Style_Image.Is_None (S.List_Style_Image) then
                  Wipe (P, First_Part);
               end if;
            when Prop_List_Style_Position =>
               if Opt_List_Style_Position.Is_Set (S.List_Style_Position) then
                  Emit (P, First_Part, Intern (S.List_Style_Position.Value));
               elsif Opt_List_Style_Position.Is_None (S.List_Style_Position)
               then
                  Wipe (P, First_Part);
               end if;
            when Prop_White_Space =>
               if Opt_White_Space.Is_Set (S.White_Space) then
                  Emit (P, First_Part, Intern (S.White_Space.Value));
               elsif Opt_White_Space.Is_None (S.White_Space) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Direction =>
               if Opt_Direction.Is_Set (S.Direction) then
                  Emit (P, First_Part, Intern (S.Direction.Value));
               elsif Opt_Direction.Is_None (S.Direction) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Unicode_Bidi =>
               if Opt_Unicode_Bidi.Is_Set (S.Unicode_Bidi) then
                  Emit (P, First_Part, Intern (S.Unicode_Bidi.Value));
               elsif Opt_Unicode_Bidi.Is_None (S.Unicode_Bidi) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Text_Overflow =>
               if Opt_Text_Overflow.Is_Set (S.Text_Overflow) then
                  Emit (P, First_Part, Intern (S.Text_Overflow.Value));
               elsif Opt_Text_Overflow.Is_None (S.Text_Overflow) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Text_Wrap_Mode =>
               if Opt_Text_Wrap_Mode.Is_Set (S.Text_Wrap_Mode) then
                  Emit (P, First_Part, Intern (S.Text_Wrap_Mode.Value));
               elsif Opt_Text_Wrap_Mode.Is_None (S.Text_Wrap_Mode) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Line_Height =>
               if Opt_Line_Height.Is_Set (S.Line_Height) then
                  Emit (P, First_Part, Intern (S.Line_Height.Value));
               elsif Opt_Line_Height.Is_None (S.Line_Height) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Display =>
               if Opt_Display.Is_Set (S.Display) then
                  Emit (P, First_Part, Intern (S.Display.Value));
               elsif Opt_Display.Is_None (S.Display) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Position =>
               if Opt_Position.Is_Set (S.Position) then
                  Emit (P, First_Part, Intern (S.Position.Value));
               elsif Opt_Position.Is_None (S.Position) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Overflow_X =>
               if Opt_Overflow.Is_Set (S.Overflow_X) then
                  Emit (P, First_Part, Intern (S.Overflow_X.Value));
               elsif Opt_Overflow.Is_None (S.Overflow_X) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Overflow_Y =>
               if Opt_Overflow.Is_Set (S.Overflow_Y) then
                  Emit (P, First_Part, Intern (S.Overflow_Y.Value));
               elsif Opt_Overflow.Is_None (S.Overflow_Y) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Visibility =>
               if Opt_Visibility.Is_Set (S.Visibility) then
                  Emit (P, First_Part, Intern (S.Visibility.Value));
               elsif Opt_Visibility.Is_None (S.Visibility) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Float =>
               if Opt_Float.Is_Set (S.Float_Mode) then
                  Emit (P, First_Part, Intern (S.Float_Mode.Value));
               elsif Opt_Float.Is_None (S.Float_Mode) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Clear =>
               if Opt_Clear.Is_Set (S.Clear_Mode) then
                  Emit (P, First_Part, Intern (S.Clear_Mode.Value));
               elsif Opt_Clear.Is_None (S.Clear_Mode) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Content =>
               if Opt_Content.Is_Set (S.Content) then
                  Emit (P, First_Part, Intern (S.Content.Value));
               elsif Opt_Content.Is_None (S.Content) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Mask_Image =>
               if Opt_Bg_Image.Is_Set (S.Mask_Image) then
                  Emit (P, First_Part, Intern (S.Mask_Image.Value));
               elsif Opt_Bg_Image.Is_None (S.Mask_Image) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Mask_Size =>
               if Opt_Mask_Size.Is_Set (S.Mask_Size) then
                  Emit (P, First_Part, Intern (S.Mask_Size.Value));
               elsif Opt_Mask_Size.Is_None (S.Mask_Size) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Mask_Position =>
               if Opt_Mask_Pos.Is_Set (S.Mask_Position) then
                  Emit (P, First_Part, Intern (S.Mask_Position.Value));
               elsif Opt_Mask_Pos.Is_None (S.Mask_Position) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Top =>
               if Opt_Top.Is_Set (S.Top) then
                  Emit (P, First_Part, Intern (S.Top.Value));
               elsif Opt_Top.Is_None (S.Top) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Right =>
               if Opt_Right.Is_Set (S.Right) then
                  Emit (P, First_Part, Intern (S.Right.Value));
               elsif Opt_Right.Is_None (S.Right) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Bottom =>
               if Opt_Bottom.Is_Set (S.Bottom) then
                  Emit (P, First_Part, Intern (S.Bottom.Value));
               elsif Opt_Bottom.Is_None (S.Bottom) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Left =>
               if Opt_Left.Is_Set (S.Left) then
                  Emit (P, First_Part, Intern (S.Left.Value));
               elsif Opt_Left.Is_None (S.Left) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Opacity =>
               if Opt_Opacity.Is_Set (S.Opacity) then
                  Emit (P, First_Part, Intern (S.Opacity.Value));
               elsif Opt_Opacity.Is_None (S.Opacity) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Cursor =>
               if Opt_Cursor.Is_Set (S.Cursor) then
                  Emit (P, First_Part, Intern (S.Cursor.Value));
               elsif Opt_Cursor.Is_None (S.Cursor) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Box_Shadow =>
               if Opt_Box_Shadow.Is_Set (S.Box_Shadow) then
                  Emit (P, First_Part, Intern (S.Box_Shadow.Value));
               elsif Opt_Box_Shadow.Is_None (S.Box_Shadow) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Object_Fit =>
               if Opt_Object_Fit.Is_Set (S.Object_Fit) then
                  Emit (P, First_Part, Intern (S.Object_Fit.Value));
               elsif Opt_Object_Fit.Is_None (S.Object_Fit) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Object_Position =>
               if Opt_Object_Pos.Is_Set (S.Object_Position) then
                  Emit (P, First_Part, Intern (S.Object_Position.Value));
               elsif Opt_Object_Pos.Is_None (S.Object_Position) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Flex_Direction =>
               if Opt_Flex_Dir.Is_Set (S.Flex_Direction) then
                  Emit (P, First_Part, Intern (S.Flex_Direction.Value));
               elsif Opt_Flex_Dir.Is_None (S.Flex_Direction) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Flex_Wrap =>
               if Opt_Flex_Wrap.Is_Set (S.Flex_Wrap) then
                  Emit (P, First_Part, Intern (S.Flex_Wrap.Value));
               elsif Opt_Flex_Wrap.Is_None (S.Flex_Wrap) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Justify_Content =>
               if Opt_Justify.Is_Set (S.Justify_Content) then
                  Emit (P, First_Part, Intern (S.Justify_Content.Value));
               elsif Opt_Justify.Is_None (S.Justify_Content) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Align_Items =>
               if Opt_Align_Items.Is_Set (S.Align_Items) then
                  Emit (P, First_Part, Intern (S.Align_Items.Value));
               elsif Opt_Align_Items.Is_None (S.Align_Items) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Align_Content =>
               if Opt_Align_Content.Is_Set (S.Align_Content) then
                  Emit (P, First_Part, Intern (S.Align_Content.Value));
               elsif Opt_Align_Content.Is_None (S.Align_Content) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Rows =>
               if Opt_Grid_Rows.Is_Set (S.Grid_Rows) then
                  Emit (P, First_Part, Intern (S.Grid_Rows.Value));
               elsif Opt_Grid_Rows.Is_None (S.Grid_Rows) then
                  Wipe (P, First_Part);
               end if;
               if Opt_Grid_Tracks.Is_Set (S.Grid_Row_Tracks) then
                  Emit (P, Tracks_Part, Intern (S.Grid_Row_Tracks.Value));
               elsif Opt_Grid_Tracks.Is_None (S.Grid_Row_Tracks) then
                  Wipe (P, Tracks_Part);
               end if;
            when Prop_Grid_Template_Areas =>
               if Opt_Grid_Areas.Is_Set (S.Grid_Template_Areas) then
                  Emit (P, First_Part, Intern (S.Grid_Template_Areas.Value));
               elsif Opt_Grid_Areas.Is_None (S.Grid_Template_Areas) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Auto_Columns =>
               if Opt_Grid_Tracks.Is_Set (S.Grid_Auto_Columns) then
                  Emit (P, First_Part, Intern (S.Grid_Auto_Columns.Value));
               elsif Opt_Grid_Tracks.Is_None (S.Grid_Auto_Columns) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Auto_Rows =>
               if Opt_Grid_Tracks.Is_Set (S.Grid_Auto_Rows) then
                  Emit (P, First_Part, Intern (S.Grid_Auto_Rows.Value));
               elsif Opt_Grid_Tracks.Is_None (S.Grid_Auto_Rows) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Auto_Flow =>
               if Opt_Grid_Flow.Is_Set (S.Grid_Auto_Flow) then
                  Emit (P, First_Part, Intern (S.Grid_Auto_Flow.Value));
               elsif Opt_Grid_Flow.Is_None (S.Grid_Auto_Flow) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Align_Self =>
               if Opt_Align_Self.Is_Set (S.Align_Self) then
                  Emit (P, First_Part, Intern (S.Align_Self.Value));
               elsif Opt_Align_Self.Is_None (S.Align_Self) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Justify_Items =>
               if Opt_Justify_Items.Is_Set (S.Justify_Items) then
                  Emit (P, First_Part, Intern (S.Justify_Items.Value));
               elsif Opt_Justify_Items.Is_None (S.Justify_Items) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Justify_Self =>
               if Opt_Justify_Self.Is_Set (S.Justify_Self) then
                  Emit (P, First_Part, Intern (S.Justify_Self.Value));
               elsif Opt_Justify_Self.Is_None (S.Justify_Self) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Flex_Grow =>
               if Opt_Flex_Grow.Is_Set (S.Flex_Grow) then
                  Emit (P, First_Part, Intern (S.Flex_Grow.Value));
               elsif Opt_Flex_Grow.Is_None (S.Flex_Grow) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Flex_Shrink =>
               if Opt_Flex_Shrink.Is_Set (S.Flex_Shrink) then
                  Emit (P, First_Part, Intern (S.Flex_Shrink.Value));
               elsif Opt_Flex_Shrink.Is_None (S.Flex_Shrink) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Flex_Basis =>
               if Opt_Flex_Basis.Is_Set (S.Flex_Basis) then
                  Emit (P, First_Part, Intern (S.Flex_Basis.Value));
               elsif Opt_Flex_Basis.Is_None (S.Flex_Basis) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Order =>
               if Opt_Order.Is_Set (S.Order) then
                  Emit (P, First_Part, Intern (S.Order.Value));
               elsif Opt_Order.Is_None (S.Order) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Column =>
               if Opt_Grid_Column.Is_Set (S.Grid_Column) then
                  Emit (P, First_Part, Intern (S.Grid_Column.Value));
               elsif Opt_Grid_Column.Is_None (S.Grid_Column) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Row =>
               if Opt_Grid_Row.Is_Set (S.Grid_Row) then
                  Emit (P, First_Part, Intern (S.Grid_Row.Value));
               elsif Opt_Grid_Row.Is_None (S.Grid_Row) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Column_Span =>
               if Opt_Grid_Col_Span.Is_Set (S.Grid_Column_Span) then
                  Emit (P, First_Part, Intern (S.Grid_Column_Span.Value));
               elsif Opt_Grid_Col_Span.Is_None (S.Grid_Column_Span) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Grid_Row_Span =>
               if Opt_Grid_Row_Span.Is_Set (S.Grid_Row_Span) then
                  Emit (P, First_Part, Intern (S.Grid_Row_Span.Value));
               elsif Opt_Grid_Row_Span.Is_None (S.Grid_Row_Span) then
                  Wipe (P, First_Part);
               end if;
            --  One field, four lines: each named or cleared line is a
            --  slot of its own.
            when Prop_Grid_Area =>
               if Opt_Grid_Lines.Is_Set (S.Grid_Lines) then
                  declare
                     Lines : constant Grid_Line_Set :=
                       Lines_Of (S.Grid_Lines.Value);
                  begin
                     for E in Grid_Line_Edge loop
                        case Lines (E).State is
                           when Line_Named   =>
                              Emit (P, Line_Part (E), Intern (Lines (E).Line));
                           when Line_Cleared => Wipe (P, Line_Part (E));
                           when Line_Unnamed => null;
                        end case;
                     end loop;
                  end;
               elsif Opt_Grid_Lines.Is_None (S.Grid_Lines) then
                  for E in Grid_Line_Edge loop
                     Wipe (P, Line_Part (E));
                  end loop;
               end if;
            when Prop_Fill =>
               if Opt_Fill.Is_Set (S.Fill) then
                  Emit (P, First_Part, Intern (S.Fill.Value));
               elsif Opt_Fill.Is_None (S.Fill) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke =>
               if Opt_Stroke.Is_Set (S.Stroke) then
                  Emit (P, First_Part, Intern (S.Stroke.Value));
               elsif Opt_Stroke.Is_None (S.Stroke) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Width =>
               if Opt_Stroke_Width.Is_Set (S.Stroke_Width) then
                  Emit (P, First_Part, Intern (S.Stroke_Width.Value));
               elsif Opt_Stroke_Width.Is_None (S.Stroke_Width) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Fill_Opacity =>
               if Opt_Fill_Opacity.Is_Set (S.Fill_Opacity) then
                  Emit (P, First_Part, Intern (S.Fill_Opacity.Value));
               elsif Opt_Fill_Opacity.Is_None (S.Fill_Opacity) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Opacity =>
               if Opt_Stroke_Opacity.Is_Set (S.Stroke_Opacity) then
                  Emit (P, First_Part, Intern (S.Stroke_Opacity.Value));
               elsif Opt_Stroke_Opacity.Is_None (S.Stroke_Opacity) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Fill_Rule =>
               if Opt_Fill_Rule.Is_Set (S.Fill_Rule) then
                  Emit (P, First_Part, Intern (S.Fill_Rule.Value));
               elsif Opt_Fill_Rule.Is_None (S.Fill_Rule) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Linecap =>
               if Opt_Stroke_Linecap.Is_Set (S.Stroke_Linecap) then
                  Emit (P, First_Part, Intern (S.Stroke_Linecap.Value));
               elsif Opt_Stroke_Linecap.Is_None (S.Stroke_Linecap) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Linejoin =>
               if Opt_Stroke_Linejoin.Is_Set (S.Stroke_Linejoin) then
                  Emit (P, First_Part, Intern (S.Stroke_Linejoin.Value));
               elsif Opt_Stroke_Linejoin.Is_None (S.Stroke_Linejoin) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Dasharray =>
               if Opt_Stroke_Dasharray.Is_Set (S.Stroke_Dasharray) then
                  Emit (P, First_Part, Intern (S.Stroke_Dasharray.Value));
               elsif Opt_Stroke_Dasharray.Is_None (S.Stroke_Dasharray) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Dashoffset =>
               if Opt_Stroke_Dashoffset.Is_Set (S.Stroke_Dashoffset) then
                  Emit (P, First_Part, Intern (S.Stroke_Dashoffset.Value));
               elsif Opt_Stroke_Dashoffset.Is_None (S.Stroke_Dashoffset) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Stroke_Miterlimit =>
               if Opt_Stroke_Miterlimit.Is_Set (S.Stroke_Miterlimit) then
                  Emit (P, First_Part, Intern (S.Stroke_Miterlimit.Value));
               elsif Opt_Stroke_Miterlimit.Is_None (S.Stroke_Miterlimit) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Border_Collapse =>
               if Opt_Border_Collapse.Is_Set (S.Border_Collapse) then
                  Emit (P, First_Part, Intern (S.Border_Collapse.Value));
               elsif Opt_Border_Collapse.Is_None (S.Border_Collapse) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Caption_Side =>
               if Opt_Caption_Side.Is_Set (S.Caption_Side) then
                  Emit (P, First_Part, Intern (S.Caption_Side.Value));
               elsif Opt_Caption_Side.Is_None (S.Caption_Side) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Border_Spacing =>
               if Opt_Border_Spacing.Is_Set (S.Border_Spacing) then
                  Emit (P, First_Part, Intern (S.Border_Spacing.Value));
               elsif Opt_Border_Spacing.Is_None (S.Border_Spacing) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Z_Index =>
               if Opt_Z_Index.Is_Set (S.Z_Index) then
                  Emit (P, First_Part, Intern (S.Z_Index.Value));
               elsif Opt_Z_Index.Is_None (S.Z_Index) then
                  Wipe (P, First_Part);
               end if;
            when Prop_Transition =>
               if Opt_Transition.Is_Set (S.Transition) then
                  Emit (P, First_Part, Intern (S.Transition.Value));
               elsif Opt_Transition.Is_None (S.Transition) then
                  Wipe (P, First_Part);
               end if;
         end case;
      end loop;
      return L;
   end Slots_Of;

   ---------------------------------------------------------------------
   --  Slots to Style_Rules
   ---------------------------------------------------------------------

   --  E a slot of background-position, -size or -repeat, which a rule set
   --  does not hold: a widget sheet refuses them.
   function Is_Geometry (E : Prop_Slot) return Boolean is
     (E.Prop = Prop_Background_Image and then E.Part /= First_Part);

   --  E a slot of text-decoration-color, -style or -thickness, on the
   --  same terms.
   function Is_Decoration_Paint (E : Prop_Slot) return Boolean is
     (E.Prop = Prop_Text_Decoration and then E.Part /= First_Part);

   procedure Take_Geometry (G : in out Background_Geometry; E : Prop_Slot)
     with Pre => Is_Geometry (E)
   is
   begin
      G (Background_Longhand'Val (E.Part)) :=
        (if E.Op = Set_Value then Background_Layers_Of (E.Val) else No_Background_Layers);
   end Take_Geometry;

   --  Apply_Property and Clear_Property answer for every property whose
   --  slot carries the whole field, which is all but the eight that
   --  carry a value per part.
   function Materialise (L : Slot_List) return Style_Rules is
      S     : Style_Rules;
      --  The four placement lines, gathered and interned as one set.
      Lines : Grid_Line_Set := Unnamed_Lines;
      Named : Boolean := False;
   begin
      for I in L'Range loop
         declare
            E : Prop_Slot renames L (I);
         begin
            if E.Prop = Prop_Grid_Area then
               Lines (Grid_Line_Edge'Val (Natural (E.Part))) :=
                 (case E.Op is
                     when Set_Value   => (Line_Named, Grid_Line_Of (E.Val)),
                     when Clear_Value => (State => Line_Cleared, others => <>));
               Named := True;
            elsif not Is_Geometry (E) and then not Is_Decoration_Paint (E)
              and then Composable_Properties (E.Prop)
            then
               case E.Op is
                  when Set_Value   => Apply_Property (S, E.Prop, E.Part, E.Val);
                  when Clear_Value => Clear_Property (S, E.Prop, E.Part);
               end case;
            end if;
         end;
      end loop;
      if Named then
         S.Grid_Lines := Set (Grid_Lines (Lines));
      end if;
      return S;
   end Materialise;

   function Rules_Of (L : Rule_Slots) return Style_Rules is
     (Materialise (L.Items (1 .. L.Count)));

   --  The field a property holding its whole value in one slot owns,
   --  from the slot's value. The rest are settled across their slots in
   --  Resolve below and take no arm here.
   procedure Resolve_Slot
     (R : in out Resolved_Style; P : CSS_Property; V : Value_Ref) is
   begin
      case P is
         when Prop_Color            => R.Color := Color_Of (V);
         when Prop_Background_Color => R.Background_Color := Color_Of (V);
         when Prop_Outline_Color    => R.Outline_Color := Color_Of (V);
         when Prop_Outline_Style    => R.Outline_Style := Outline_Style_Of (V);
         when Prop_Outline_Offset   => R.Outline_Offset := Length_Of (V);
         when Prop_Width            => R.Width := Size_Of (V);
         when Prop_Height           => R.Height := Size_Of (V);
         when Prop_Min_Width        => R.Min_Width := Size_Of (V);
         when Prop_Max_Width        => R.Max_Width := Size_Of (V);
         when Prop_Min_Height       => R.Min_Height := Size_Of (V);
         when Prop_Max_Height       => R.Max_Height := Size_Of (V);
         when Prop_Box_Sizing       => R.Box_Sizing := Box_Sizing_Of (V);
         when Prop_Font_Family      =>
            R.Font_Family := Resolve_Font_Family (Opt_Font.Val (Font_Family_Of (V)));
         when Prop_Font_Size        => R.Font_Size := Length_Of (V);
         when Prop_Font_Weight      =>
            R.Font_Weight := Computed_Weight (Font_Weight_Of (V), Default_Font_Weight);
         when Prop_Font_Style       => R.Font_Style := Font_Style_Of (V);
         when Prop_Text_Align       => R.Text_Align := Text_Align_Of (V);
         when Prop_Vertical_Align   => R.Vertical_Align := Vertical_Align_Of (V);
         when Prop_List_Style_Type  => R.List_Style_Type := List_Style_Type_Of (V);
         when Prop_List_Style_Image => R.List_Style_Image := List_Style_Image_Of (V);
         when Prop_List_Style_Position =>
            R.List_Style_Position := List_Style_Position_Of (V);
         when Prop_White_Space      => R.White_Space := White_Space_Of (V);
         when Prop_Text_Overflow    => R.Text_Overflow := Text_Overflow_Of (V);
         when Prop_Text_Wrap_Mode   => R.Text_Wrap_Mode := Text_Wrap_Mode_Of (V);
         when Prop_Line_Height      => R.Line_Height := Line_Height_Of (V);
         when Prop_Direction        => R.Direction := Direction_Of (V);
         when Prop_Unicode_Bidi     => R.Unicode_Bidi := Unicode_Bidi_Of (V);
         when Prop_Display          => R.Display := Display_Of (V);
         when Prop_Position         => R.Position := Position_Of (V);
         when Prop_Visibility       => R.Visibility := Visibility_Of (V);
         when Prop_Float            => R.Float_Mode := Float_Kind_Of (V);
         when Prop_Clear            => R.Clear_Mode := Clear_Of (V);
         when Prop_Content          => R.Content := Content_Of (V);
         when Prop_Mask_Image       => R.Mask_Image := Background_Image_Of (V);
         when Prop_Mask_Size        => R.Mask_Size := Mask_Size_Of (V);
         when Prop_Mask_Position    => R.Mask_Position := Object_Position_Of (V);
         when Prop_Top              => R.Top := Inset_Of (V);
         when Prop_Right            => R.Right := Inset_Of (V);
         when Prop_Bottom           => R.Bottom := Inset_Of (V);
         when Prop_Left             => R.Left := Inset_Of (V);
         when Prop_Opacity          => R.Opacity := Opacity_Of (V);
         when Prop_Cursor           => R.Cursor := Cursor_Of (V);
         when Prop_Box_Shadow       => R.Box_Shadow := Box_Shadow_Of (V);
         when Prop_Object_Fit       => R.Object_Fit := Object_Fit_Of (V);
         when Prop_Object_Position  => R.Object_Position := Object_Position_Of (V);
         when Prop_Flex_Direction   => R.Flex_Direction := Flex_Direction_Of (V);
         when Prop_Flex_Wrap        => R.Flex_Wrap := Flex_Wrap_Of (V);
         when Prop_Justify_Content  => R.Justify_Content := Justify_Content_Of (V);
         when Prop_Align_Items      => R.Align_Items := Align_Items_Of (V);
         when Prop_Align_Content    => R.Align_Content := Align_Content_Of (V);
         when Prop_Justify_Items    => R.Justify_Items := Justify_Of (V);
         when Prop_Grid_Template_Areas => R.Grid_Template_Areas := Grid_Areas_Of (V);
         when Prop_Grid_Auto_Columns => R.Auto_Columns := Tracks_Id_Of (V);
         when Prop_Grid_Auto_Rows   => R.Auto_Rows := Tracks_Id_Of (V);
         when Prop_Grid_Auto_Flow   => R.Grid_Auto_Flow := Grid_Auto_Flow_Of (V);
         when Prop_Align_Self       => R.Align_Self := Align_Self_Of (V);
         when Prop_Justify_Self     => R.Justify_Self := Justify_Of (V);
         when Prop_Flex_Grow        => R.Flex_Grow := Flex_Grow_Of (V);
         when Prop_Flex_Shrink      => R.Flex_Shrink := Flex_Shrink_Of (V);
         when Prop_Flex_Basis       => R.Flex_Basis := Flex_Basis_Of (V);
         when Prop_Order            => R.Order := Order_Of (V);
         when Prop_Grid_Column      => R.Grid_Column := Grid_Column_Of (V);
         when Prop_Grid_Row         => R.Grid_Row := Grid_Row_Of (V);
         when Prop_Grid_Column_Span => R.Grid_Column_Span := Grid_Column_Span_Of (V);
         when Prop_Grid_Row_Span    => R.Grid_Row_Span := Grid_Row_Span_Of (V);
         when Prop_Fill             => R.Fill := Paint_Id_Of (V);
         when Prop_Stroke           => R.Stroke := Paint_Id_Of (V);
         when Prop_Stroke_Width     => R.Stroke_Width := Length_Of (V);
         when Prop_Fill_Opacity     => R.Fill_Opacity := Opacity_Of (V);
         when Prop_Stroke_Opacity   => R.Stroke_Opacity := Opacity_Of (V);
         when Prop_Fill_Rule        => R.Fill_Rule := Fill_Rule_Of (V);
         when Prop_Stroke_Linecap   => R.Stroke_Linecap := Stroke_Linecap_Of (V);
         when Prop_Stroke_Linejoin  => R.Stroke_Linejoin := Stroke_Linejoin_Of (V);
         when Prop_Stroke_Dasharray => R.Stroke_Dasharray := Dash_Array_Of (V);
         when Prop_Stroke_Dashoffset => R.Stroke_Dashoffset := Length_Of (V);
         when Prop_Stroke_Miterlimit => R.Stroke_Miterlimit := Miter_Limit_Of (V);
         when Prop_Border_Collapse  => R.Border_Collapse := Border_Collapse_Of (V);
         when Prop_Border_Spacing   => R.Border_Spacing := Dash_Array_Of (V);
         when Prop_Caption_Side     => R.Caption_Side := Caption_Side_Of (V);
         when Prop_Overflow_Wrap    => R.Overflow_Wrap := Overflow_Wrap_Of (V);
         when Prop_Z_Index          => R.Z_Index := Z_Index_Of (V);
         when Prop_Transition       => R.Transition := Transition_Of (V);
         when Prop_Border_Radius | Prop_Border_Width | Prop_Border_Color
            | Prop_Border_Style | Prop_Outline_Width | Prop_Padding | Prop_Margin
            | Prop_Overflow | Prop_Overflow_X | Prop_Overflow_Y | Prop_Gap
            | Prop_Grid_Columns | Prop_Grid_Rows | Prop_Grid_Area
            | Prop_Background_Image | Prop_Transform | Prop_Text_Decoration =>
            null;
      end case;
   end Resolve_Slot;

   --  The value of each part of Prop_Transform, none as No_Value_Ref.
   type Translations is array (First_Part .. Translate_Part) of Value_Ref;

   --  Both moves as Resolved_Style.Translation holds them.
   function Both (Moves : Translations) return Value_Ref is
      function Held (P : Slot_Part) return Object_Position_Value is
         V : constant Object_Position_Value :=
           (if Moves (P) = No_Value_Ref then Default_Object_Position
            else Object_Position_Of (Moves (P)));
      begin
         --  One a full arena refused reads as no length either.
         return (if V.Kind = Length_Pos then V else Object_Position (Zero_Length, Zero_Length));
      end Held;
      A : constant Object_Position_Value := Held (First_Part);
      B : constant Object_Position_Value := Held (Translate_Part);
   begin
      return Intern (CSS_Box (Top    => A.X_Offset, Right => A.Y_Offset,
                              Bottom => B.X_Offset, Left  => B.Y_Offset));
   end Both;

   --  What a rule set naming nothing resolves to: every field at its
   --  initial value, the groups at their narrowest shape.
   Unset_Resolved : constant Resolved_Style := Resolve (Empty_Style);

   --  The slots read straight into the fields they name, on the terms
   --  Resolve (Style_Rules) reads the record Rules_Of would build: a
   --  cleared key holds the initial value, which Unset_Resolved already
   --  does, and the fields one property's value reaches through
   --  another's -- the edge groups, gap's two axes, the placement lines,
   --  outline-width under outline-style, the overflow pair -- are
   --  gathered and settled after the walk.
   procedure Resolve_Into
     (R : in out Resolved_Style; Slots : Slot_List; Into : Value_Arena) is
      Radius      : Corner_Radii := [others => Opt_Length.Get_Default];
      Widths      : Edge_Lengths := [others => Zero_Length];
      Width_Given : array (Edge) of Boolean := [others => False];
      Styles      : Edge_Styles := [others => Opt_Edge_Style.Get_Default];
      Colors      : Edge_Colors := [others => Opt_Edge_Color.Get_Default];
      Pad         : CSS_Box_Sides := [others => Opt_Length.Get_Default];
      Gaps        : Gap_Value := Default_Gap;
      Lines       : Grid_Line_Set := Unnamed_Lines;
      Geometry    : Background_Geometry := [others => No_Background_Layers];
      Moves       : Translations := [others => No_Value_Ref];
      Decoration  : Decoration_Value;
      Outline_W   : Length_Value := Opt_Outline_Width.Get_Default;
      Over_X      : Overflow_Value := Opt_Overflow.Get_Default;
      Over_Y      : Overflow_Value := Opt_Overflow.Get_Default;
      Radius_Named, Border_Named, Colors_Named, Pad_Named : Boolean := False;
      Gap_Named, Lines_Named : Boolean := False;
   begin
      for I in Slots'Range loop
         declare
            E    : Prop_Slot renames Slots (I);
            V    : Value_Ref renames E.Val;
            Set  : constant Boolean := E.Op = Set_Value;
            Edge_At : constant Edge := Edge'Val (Natural (E.Part));
         begin
            case E.Prop is
               when Prop_Border_Radius =>
                  Radius_Named := True;
                  if Set then
                     Radius (Corner'Val (Natural (E.Part))) := Length_Of (V);
                  end if;
               when Prop_Border_Width =>
                  Border_Named := True;
                  if Set then
                     Widths (Edge_At) := Length_Of (V);
                     Width_Given (Edge_At) := True;
                  end if;
               when Prop_Border_Style =>
                  Border_Named := True;
                  if Set then
                     Styles (Edge_At) := Edge_Style_Of (V);
                  end if;
               when Prop_Border_Color =>
                  Colors_Named := True;
                  if Set then
                     Colors (Edge_At) := Color_Of (V);
                  end if;
               when Prop_Padding =>
                  Pad_Named := True;
                  if Set then
                     Pad (Edge_At) := Length_Of (V);
                  end if;
               when Prop_Margin =>
                  if Set then
                     R.Margin (Edge_At) := Margin_Of (V);
                  end if;
               --  Each axis set folds onto what an earlier one left.
               when Prop_Gap =>
                  if Set then
                     declare
                        Axis : constant Gap_Value :=
                          (if E.Part = Gap_Row_Part then Gap_Row (Length_Of (V))
                           else Gap_Column (Length_Of (V)));
                     begin
                        Gaps := (if Gap_Named then Overlay (Gaps, Axis) else Axis);
                        Gap_Named := True;
                     end;
                  end if;
               when Prop_Grid_Area =>
                  Lines_Named := True;
                  Lines (Grid_Line_Edge'Val (Natural (E.Part))) :=
                    (if Set then (Line_Named, Grid_Line_Of (V))
                     else (State => Line_Cleared, others => <>));
               when Prop_Background_Image =>
                  if Is_Geometry (E) then
                     Take_Geometry (Geometry, E);
                  elsif Set then
                     R.Background_Image := Background_Image_Of (V);
                  end if;
               when Prop_Transform =>
                  Moves (E.Part) := V;
               when Prop_Text_Decoration =>
                  if Set then
                     case E.Part is
                        when First_Part =>
                           R.Text_Decoration := Text_Decoration_Of (V);
                        when Decoration_Color_Part =>
                           Decoration.Color := Color_Of (V);
                        when Decoration_Style_Part =>
                           Decoration.Style := Text_Decoration_Style_Of (V);
                        when Decoration_Thickness_Part =>
                           Decoration.Thickness := Decoration_Thickness_Of (V);
                     end case;
                  end if;
               when Prop_Grid_Columns =>
                  if Set then
                     if E.Part = Tracks_Part then
                        R.Column_Tracks := Tracks_Id_Of (V);
                     else
                        R.Grid_Columns := Grid_Columns_Of (V);
                     end if;
                  end if;
               when Prop_Grid_Rows =>
                  if Set then
                     if E.Part = Tracks_Part then
                        R.Row_Tracks := Tracks_Id_Of (V);
                     else
                        R.Grid_Rows := Grid_Rows_Of (V);
                     end if;
                  end if;
               when Prop_Outline_Width =>
                  if Set then
                     Outline_W := Length_Of (V);
                  end if;
               when Prop_Overflow_X =>
                  if Set then
                     Over_X := Overflow_Of (V);
                  end if;
               when Prop_Overflow_Y =>
                  if Set then
                     Over_Y := Overflow_Of (V);
                  end if;
               --  A rule set holds the shorthand as its two axes.
               when Prop_Overflow =>
                  null;
               when others =>
                  if Set then
                     Resolve_Slot (R, E.Prop, V);
                  end if;
            end case;
         end;
      end loop;

      if Radius_Named then
         R.Border_Radius := Narrow_Radius (Radius);
      end if;
      if Border_Named then
         R.Border_Width :=
           Narrow_Border_Width
             ([for E in Edge => Used_Border_Width (Widths (E), Width_Given (E), Styles (E))]);
         R.Border_Style := Narrow_Border_Style (Styles);
      end if;
      if Colors_Named then
         R.Border_Color := Narrow_Border_Color (Colors);
      end if;
      if Pad_Named then
         R.Padding := Narrow_Box (Pad);
      end if;
      if Gap_Named then
         R.Gap := Gaps;
      end if;
      if Lines_Named then
         R.Grid_Lines := Grid_Lines_In (Lines, Into);
      end if;
      R.Background_Geometry := Geometry_Id (Geometry);
      if Moves /= [Moves'Range => No_Value_Ref] then
         R.Translation := Both (Moves);
      end if;
      if Decoration /= (others => <>) then
         R.Decorations := Decorations_Id (Payload (Store_Decoration (Decoration, Into)));
      end if;
      R.Outline_Width :=
        (if R.Outline_Style = Outline_None then Default_Outline_Width else Outline_W);
      --  The axes compute together (CSS Overflow 3, 3.1).
      R.Overflow_X := Computed_Overflow (Over_X, Over_Y);
      R.Overflow_Y := Computed_Overflow (Over_Y, Over_X);
   end Resolve_Into;

   function Resolve_List (Slots : Slot_List) return Resolved_Style is
   begin
      return R : Resolved_Style := Unset_Resolved do
         Resolve_Into (R, Slots, Scope_Values);
      end return;
   end Resolve_List;

   function Resolve (L : Rule_Slots) return Resolved_Style is
     (Resolve_List (L.Items (1 .. L.Count)));

   procedure Intern_Lines (L : Rule_Slots) is
      Into  : constant Value_Arena := Scope_Values;
      Lines : Grid_Line_Set := Unnamed_Lines;
      Named : Boolean := False;
      Id    : Grid_Lines_Id with Unreferenced;
      Geometry : Background_Geometry := [others => No_Background_Layers];
      Held     : Background_Geometry_Id with Unreferenced;
      Moves    : Translations := [others => No_Value_Ref];
      Moved    : Value_Ref with Unreferenced;
   begin
      for I in 1 .. L.Count loop
         if L.Items (I).Prop = Prop_Grid_Area then
            Lines (Grid_Line_Edge'Val (Natural (L.Items (I).Part))) :=
              (case L.Items (I).Op is
                  when Set_Value   => (Line_Named, Grid_Line_Of (L.Items (I).Val)),
                  when Clear_Value => (State => Line_Cleared, others => <>));
            Named := True;
         elsif Is_Geometry (L.Items (I)) then
            Take_Geometry (Geometry, L.Items (I));
         elsif L.Items (I).Prop = Prop_Transform then
            Moves (L.Items (I).Part) := L.Items (I).Val;
         end if;
      end loop;
      if Named then
         Id := Grid_Lines_In (Lines, Into);
      end if;
      Held := Geometry_Id (Geometry);
      if Moves /= [Moves'Range => No_Value_Ref] then
         Moved := Both (Moves);
      end if;
   end Intern_Lines;

   function Is_Current (C : Color_Value) return Boolean is
     (C.Kind = Named and then C.Name = Current_Color);

   function Used_Current_Color (Style : Resolved_Style) return Color_Value is
     (if Style.Color.Kind = Named
        and then Style.Color.Name in Inherit | Current_Color
      then C (Black)
      else Style.Color);

   procedure Use_Current_Color (Style : in out Resolved_Style) is
      Into : constant Value_Arena := Scope_Values;
      Used : Color_Value;
   begin
      if Is_Current (Style.Color) then
         Style.Color := Default_Color;
      end if;
      Used := Used_Current_Color (Style);

      if Is_Current (Style.Background_Color) then
         Style.Background_Color := Used;
         Style.Current_Colored (CC_Background) := True;
      end if;
      if Is_Current (Style.Outline_Color) then
         Style.Outline_Color := Used;
         Style.Current_Colored (CC_Outline) := True;
      end if;
      if Is_Current (Style.Box_Shadow.Color) then
         Style.Box_Shadow.Color := Used;
         Style.Current_Colored (CC_Shadow) := True;
      end if;

      case Style.Border_Color.Kind is
         when Gap_Uniform =>
            if Is_Current (Style.Border_Color.All_Edges) then
               Style.Border_Color.All_Edges := Used;
               for E in Edge loop
                  Style.Current_Colored (Border_Field (E)) := True;
               end loop;
            end if;
         when Per_Edge =>
            for E in Edge loop
               if Is_Current (Style.Border_Color.Edges (E)) then
                  Style.Border_Color.Edges (E) := Used;
                  Style.Current_Colored (Border_Field (E)) := True;
               end if;
            end loop;
      end case;

      --  A gradient is shared by handle, so one with a stop changed is
      --  interned as its own.
      if Style.Background_Image.Kind = Linear_Gradient_Image then
         declare
            G : constant access constant Linear_Gradient_Value :=
              Gradient_Of (Style.Background_Image.Gradient);
         begin
            if G /= null
              and then (for some I in 1 .. G.Stop_Count => Is_Current (G.Stops (I).Color))
            then
               declare
                  Stops : Gradient_Stop_Array := G.Stops;
               begin
                  for I in 1 .. G.Stop_Count loop
                     if Is_Current (Stops (I).Color) then
                        Stops (I).Color := Used;
                     end if;
                  end loop;
                  Style.Background_Image :=
                    Linear_Gradient_In (G.Angle, Stops, G.Stop_Count, Into);
               end;
            end if;
         end;
      end if;
   end Use_Current_Color;

   ---------------------------------------------------------------------
   --  Filling a list one value at a time
   ---------------------------------------------------------------------

   --  Insert-or-replace on the key, which holds the list ordered and
   --  one slot deep per key.
   procedure Put (L : in out Rule_Slots; E : Prop_Slot) is
      I : Positive := 1;
   begin
      while I <= L.Count and then Precedes (L.Items (I), E) loop
         I := I + 1;
      end loop;

      if I <= L.Count
        and then L.Items (I).Prop = E.Prop
        and then L.Items (I).Part = E.Part
      then
         L.Items (I) := E;
         return;
      end if;

      --  A full list holds every key Slots_Of emits, so a key arriving
      --  past the cap is one outside that set -- a property that gained
      --  a part, or a caller naming a part Slots_Of leaves unnamed.
      --  Saying so beats the slice assignment below faulting on an
      --  index nothing explains. parser_slots_test holds the set closed
      --  over every property and part the two Apply_Property can name.
      if L.Count >= Max_Rule_Slots then
         raise Program_Error with
           "css: " & E.Prop'Image & " part" & E.Part'Image
           & " is a rule-set key past the" & Natural'Image (Max_Rule_Slots)
           & " Slots_Of names";
      end if;

      L.Items (I + 1 .. L.Count + 1) := L.Items (I .. L.Count);
      L.Items (I) := E;
      L.Count := L.Count + 1;
   end Put;

   --  Leaves the key unnamed, and the freed entry at its default so
   --  that two lists carrying the same slots carry the same bytes.
   procedure Take_Out
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part) is
   begin
      for I in 1 .. L.Count loop
         if L.Items (I).Prop = P and then L.Items (I).Part = Part then
            L.Items (I .. L.Count - 1) := L.Items (I + 1 .. L.Count);
            L.Items (L.Count) := (others => <>);
            L.Count := L.Count - 1;
            return;
         end if;
      end loop;
   end Take_Out;

   --  Every part the property owns leaves at once, which is what a
   --  whole value answers for: a shorthand takes over from a longhand
   --  ahead of it.
   procedure Take_Out_All (L : in out Rule_Slots; P : CSS_Property) is
      Kept : Natural := 0;
   begin
      for I in 1 .. L.Count loop
         if L.Items (I).Prop /= P then
            Kept := Kept + 1;
            L.Items (Kept) := L.Items (I);
         end if;
      end loop;

      for I in Kept + 1 .. L.Count loop
         L.Items (I) := (others => <>);
      end loop;

      L.Count := Kept;
   end Take_Out_All;

   --  One side, edge or corner of a whole group value, as Set and
   --  Set_Margin split it.
   function Side_Of (B : CSS_Box_Value; E : Edge) return Length_Value is
     (case B.Kind is
         when Gap_Uniform => B.All_Sides,
         when Axis        => (if E in Top | Bottom then B.Vertical else B.Horizontal),
         when Per_Side    => B.Sides (E));

   function Edge_Of (W : Border_Width_Value; E : Edge) return Length_Value is
     (case W.Kind is
         when Gap_Uniform => W.All_Edges,
         when Per_Edge    => W.Edges (E));

   function Edge_Of (C : Border_Color_Value; E : Edge) return Color_Value is
     (case C.Kind is
         when Gap_Uniform => C.All_Edges,
         when Per_Edge    => C.Edges (E));

   function Edge_Of (S : Border_Style_Value; E : Edge) return Border_Style_Kind is
     (case S.Kind is
         when Gap_Uniform => S.All_Edges,
         when Per_Edge    => S.Edges (E));

   function Corner_Of (R : Border_Radius_Value; C : Corner) return Length_Value is
     (case R.Kind is
         when Gap_Uniform => R.All_Corners,
         when Per_Corner  => R.Corners (C));

   function Edge_Part (E : Edge) return Slot_Part is (Slot_Part (Edge'Pos (E)));

   --  A track list P names at Part: none is the part named as holding
   --  nothing.
   procedure Put_Tracks
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part; Id : Grid_Tracks_Id) is
   begin
      Put (L, (if Id = No_Grid_Tracks then (P, Part, Clear_Value, No_Value_Ref)
               else (P, Part, Set_Value, Intern (Id))));
   end Put_Tracks;

   --  The slots a whole value of P comes to, which are the slots
   --  Slots_Of answers for a rule set naming P alone: a group's four
   --  parts, gap's axes the value names, overflow's two axes, one slot
   --  for the rest. Each value is read and interned again as Slots_Of
   --  does, so the references are the ones it would write.
   procedure Put_Whole (L : in out Rule_Slots; P : CSS_Property; R : Value_Ref) is
      procedure Emit (Part : Slot_Part; V : Value_Ref) with Inline;
      procedure Emit (Part : Slot_Part; V : Value_Ref) is
      begin
         Put (L, (P, Part, Set_Value, V));
      end Emit;
   begin
      case P is
         when Prop_Padding =>
            declare
               B : constant CSS_Box_Value := Box_Of (R);
            begin
               for E in Edge loop
                  Emit (Edge_Part (E), Intern (Side_Of (B, E)));
               end loop;
            end;
         when Prop_Margin =>
            declare
               B : constant CSS_Box_Value := Box_Of (R);
            begin
               for E in Edge loop
                  Emit (Edge_Part (E), Intern (Margin (Side_Of (B, E))));
               end loop;
            end;
         when Prop_Border_Width =>
            declare
               W : constant Border_Width_Value := Border_Width_Of (R);
            begin
               for E in Edge loop
                  Emit (Edge_Part (E), Intern (Edge_Of (W, E)));
               end loop;
            end;
         when Prop_Border_Color =>
            declare
               C : constant Border_Color_Value := Border_Color_Of (R);
            begin
               for E in Edge loop
                  Emit (Edge_Part (E), Intern (Edge_Of (C, E)));
               end loop;
            end;
         when Prop_Border_Style =>
            declare
               S : constant Border_Style_Value := Border_Style_Of (R);
            begin
               for E in Edge loop
                  Emit (Edge_Part (E), Intern (Edge_Of (S, E)));
               end loop;
            end;
         when Prop_Border_Radius =>
            declare
               B : constant Border_Radius_Value := Border_Radius_Of (R);
            begin
               for C in Corner loop
                  Emit (Slot_Part (Corner'Pos (C)), Intern (Corner_Of (B, C)));
               end loop;
            end;
         when Prop_Gap =>
            declare
               G : constant Gap_Value := Gap_Of (R);
            begin
               if G.Kind = Gap_Uniform then
                  Emit (Gap_Row_Part, Intern (G.All_Gap));
                  Emit (Gap_Column_Part, Intern (G.All_Gap));
               else
                  if G.Has_Row then
                     Emit (Gap_Row_Part, Intern (G.Row_Gap));
                  end if;
                  if G.Has_Column then
                     Emit (Gap_Column_Part, Intern (G.Column_Gap));
                  end if;
               end if;
            end;
         when Prop_Background_Image | Prop_Mask_Image =>
            Emit (First_Part, Intern (Background_Image_Of (R)));
         when Prop_Width | Prop_Height | Prop_Min_Width | Prop_Max_Width
            | Prop_Min_Height | Prop_Max_Height =>
            Emit (First_Part, Intern (Size_Of (R)));
         when Prop_Box_Sizing    => Emit (First_Part, Intern (Box_Sizing_Of (R)));
         when Prop_Font_Family   => Emit (First_Part, Intern (Font_Family_Of (R)));
         when Prop_List_Style_Type => Emit (First_Part, Intern (List_Style_Type_Of (R)));
         when Prop_List_Style_Image => Emit (First_Part, Intern (List_Style_Image_Of (R)));
         when Prop_Line_Height   => Emit (First_Part, Intern (Line_Height_Of (R)));
         when Prop_Content       => Emit (First_Part, Intern (Content_Of (R)));
         when Prop_Mask_Size     => Emit (First_Part, Intern (Mask_Size_Of (R)));
         when Prop_Mask_Position | Prop_Object_Position | Prop_Transform =>
            Emit (First_Part, Intern (Object_Position_Of (R)));
         when Prop_Top | Prop_Right | Prop_Bottom | Prop_Left =>
            Emit (First_Part, Intern (Inset_Of (R)));
         when Prop_Box_Shadow    => Emit (First_Part, Intern (Box_Shadow_Of (R)));
         when Prop_Flex_Basis    => Emit (First_Part, Intern (Flex_Basis_Of (R)));
         when Prop_Transition    => Emit (First_Part, Intern (Transition_Of (R)));
         when Prop_Color | Prop_Background_Color | Prop_Outline_Color =>
            Emit (First_Part, Intern (Color_Of (R)));
         --  The value names the count; the track list and the row line
         --  names are the second parts, which the four-argument form
         --  takes.
         when Prop_Grid_Columns => Emit (First_Part, Intern (Grid_Columns_Of (R)));
         when Prop_Grid_Rows    => Emit (First_Part, Intern (Grid_Rows_Of (R)));
         --  The area its four lines name (CSS Grid 8.4).
         when Prop_Grid_Area =>
            declare
               Area : constant Grid_Line_Set := Area_Lines (Grid_Area_Of (R));
            begin
               for E in Grid_Line_Edge loop
                  Emit (Line_Part (E), Intern (Area (E).Line));
               end loop;
            end;
         --  The shorthand owns no slot and is both axes.
         when Prop_Overflow =>
            Put (L, (Prop_Overflow_X, First_Part, Set_Value, Intern (Overflow_Of (R))));
            Put (L, (Prop_Overflow_Y, First_Part, Set_Value, Intern (Overflow_Of (R))));

         when Prop_Outline_Width | Prop_Outline_Offset | Prop_Font_Size
            | Prop_Stroke_Width | Prop_Stroke_Dashoffset =>
            Emit (First_Part, Intern (Length_Of (R)));
         when Prop_Outline_Style => Emit (First_Part, Intern (Outline_Style_Of (R)));
         when Prop_Font_Weight   => Emit (First_Part, Intern (Font_Weight_Of (R)));
         when Prop_Font_Style    => Emit (First_Part, Intern (Font_Style_Of (R)));
         when Prop_Text_Align    => Emit (First_Part, Intern (Text_Align_Of (R)));
         when Prop_Vertical_Align => Emit (First_Part, Intern (Vertical_Align_Of (R)));
         when Prop_Text_Decoration => Emit (First_Part, Intern (Text_Decoration_Of (R)));
         when Prop_List_Style_Position =>
            Emit (First_Part, Intern (List_Style_Position_Of (R)));
         when Prop_White_Space   => Emit (First_Part, Intern (White_Space_Of (R)));
         when Prop_Text_Overflow => Emit (First_Part, Intern (Text_Overflow_Of (R)));
         when Prop_Text_Wrap_Mode => Emit (First_Part, Intern (Text_Wrap_Mode_Of (R)));
         when Prop_Direction     => Emit (First_Part, Intern (Direction_Of (R)));
         when Prop_Unicode_Bidi  => Emit (First_Part, Intern (Unicode_Bidi_Of (R)));
         when Prop_Display       => Emit (First_Part, Intern (Display_Of (R)));
         when Prop_Position      => Emit (First_Part, Intern (Position_Of (R)));
         when Prop_Overflow_X | Prop_Overflow_Y =>
            Emit (First_Part, Intern (Overflow_Of (R)));
         when Prop_Visibility    => Emit (First_Part, Intern (Visibility_Of (R)));
         when Prop_Float         => Emit (First_Part, Intern (Float_Kind_Of (R)));
         when Prop_Clear         => Emit (First_Part, Intern (Clear_Of (R)));
         when Prop_Opacity | Prop_Fill_Opacity | Prop_Stroke_Opacity =>
            Emit (First_Part, Intern (Opacity_Of (R)));
         when Prop_Cursor        => Emit (First_Part, Intern (Cursor_Of (R)));
         when Prop_Object_Fit    => Emit (First_Part, Intern (Object_Fit_Of (R)));
         when Prop_Flex_Direction => Emit (First_Part, Intern (Flex_Direction_Of (R)));
         when Prop_Flex_Wrap     => Emit (First_Part, Intern (Flex_Wrap_Of (R)));
         when Prop_Justify_Content => Emit (First_Part, Intern (Justify_Content_Of (R)));
         when Prop_Align_Items   => Emit (First_Part, Intern (Align_Items_Of (R)));
         when Prop_Align_Content => Emit (First_Part, Intern (Align_Content_Of (R)));
         when Prop_Justify_Items | Prop_Justify_Self =>
            Emit (First_Part, Intern (Justify_Of (R)));
         when Prop_Grid_Template_Areas => Emit (First_Part, Intern (Grid_Areas_Of (R)));
         when Prop_Grid_Auto_Columns | Prop_Grid_Auto_Rows =>
            Put_Tracks (L, P, First_Part, Tracks_Id_Of (R));
         when Prop_Grid_Auto_Flow => Emit (First_Part, Intern (Grid_Auto_Flow_Of (R)));
         when Prop_Align_Self    => Emit (First_Part, Intern (Align_Self_Of (R)));
         when Prop_Flex_Grow     => Emit (First_Part, Intern (Flex_Grow_Of (R)));
         when Prop_Flex_Shrink   => Emit (First_Part, Intern (Flex_Shrink_Of (R)));
         when Prop_Order         => Emit (First_Part, Intern (Order_Of (R)));
         when Prop_Grid_Column   => Emit (First_Part, Intern (Grid_Column_Of (R)));
         when Prop_Grid_Row      => Emit (First_Part, Intern (Grid_Row_Of (R)));
         when Prop_Grid_Column_Span => Emit (First_Part, Intern (Grid_Column_Span_Of (R)));
         when Prop_Grid_Row_Span => Emit (First_Part, Intern (Grid_Row_Span_Of (R)));
         when Prop_Fill | Prop_Stroke => Emit (First_Part, Intern (Paint_Id_Of (R)));
         when Prop_Fill_Rule     => Emit (First_Part, Intern (Fill_Rule_Of (R)));
         when Prop_Stroke_Linecap => Emit (First_Part, Intern (Stroke_Linecap_Of (R)));
         when Prop_Stroke_Linejoin => Emit (First_Part, Intern (Stroke_Linejoin_Of (R)));
         when Prop_Stroke_Dasharray | Prop_Border_Spacing =>
            Emit (First_Part, Intern (Dash_Array_Of (R)));
         when Prop_Stroke_Miterlimit => Emit (First_Part, Intern (Miter_Limit_Of (R)));
         when Prop_Border_Collapse => Emit (First_Part, Intern (Border_Collapse_Of (R)));
         when Prop_Caption_Side  => Emit (First_Part, Intern (Caption_Side_Of (R)));
         when Prop_Overflow_Wrap => Emit (First_Part, Intern (Overflow_Wrap_Of (R)));
         when Prop_Z_Index       => Emit (First_Part, Intern (Z_Index_Of (R)));
      end case;
   end Put_Whole;

   --  Work with the write scope on Home when it is an arena: the values
   --  a slot list takes from a reference into an arena are interned
   --  where it lives, so a value of an arena's is never copied to the
   --  global stores, and one interned again there is the reference it
   --  was.
   procedure In_Home (Home : Value_Arena; Work : not null access procedure) is
      Saved : Value_Arena;
   begin
      Arenas.Enter (Home, Saved);
      Work.all;
      Arenas.Leave (Saved);
   exception
      when others =>
         Arenas.Leave (Saved);
         raise;
   end In_Home;

   procedure Apply_Property
     (L : in out Rule_Slots; P : CSS_Property; R : Value_Ref)
   is
      procedure Work is
      begin
         Take_Out_All (L, P);
         Put_Whole (L, P, R);
      end Work;
   begin
      if Is_Local (R) then
         In_Home (Ref_Arena (R), Work'Access);
      else
         Work;
      end if;
   end Apply_Property;

   --  One part, on the terms the record's four-argument Apply_Property
   --  states; a property outside Parted_Properties takes its whole value.
   procedure Apply_Part
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part;
      R : Value_Ref)
   is
      procedure Emit (At_Part : Slot_Part; V : Value_Ref) with Inline;
      procedure Emit (At_Part : Slot_Part; V : Value_Ref) is
      begin
         Put (L, (P, At_Part, Set_Value, V));
      end Emit;
   begin
      Take_Out (L, P, Part);
      case P is
         when Prop_Grid_Area | Prop_Background_Image | Prop_Transform
            | Prop_Text_Decoration =>
            Put (L, (P, Part, Set_Value, R));
         when Prop_Border_Radius | Prop_Border_Width | Prop_Padding =>
            Emit (Part, Intern (Length_Of (R)));
         when Prop_Border_Color =>
            Emit (Part, Intern (Color_Of (R)));
         when Prop_Border_Style =>
            Emit (Part, Intern (Edge_Style_Of (R)));
         when Prop_Margin =>
            Emit (Part, Intern (Margin_Of (R)));
         when Prop_Gap =>
            Emit ((if Part = Gap_Row_Part then Gap_Row_Part else Gap_Column_Part),
                  Intern (Length_Of (R)));
         when Prop_Grid_Columns =>
            if Part = Tracks_Part then
               Put_Tracks (L, P, Part, Tracks_Id_Of (R));
            else
               Emit (First_Part, Intern (Grid_Columns_Of (R)));
            end if;
         when Prop_Grid_Rows =>
            if Part = Tracks_Part then
               Put_Tracks (L, P, Part, Tracks_Id_Of (R));
            else
               Emit (First_Part, Intern (Grid_Rows_Of (R)));
            end if;
         when Prop_Overflow =>
            null;
         when others =>
            Put_Whole (L, P, R);
      end case;
   end Apply_Part;

   procedure Apply_Property
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part;
      R : Value_Ref)
   is
      procedure Work is
      begin
         Apply_Part (L, P, Part, R);
      end Work;
   begin
      if Is_Local (R) then
         In_Home (Ref_Arena (R), Work'Access);
      else
         Apply_Part (L, P, Part, R);
      end if;
   end Apply_Property;

   --  The slots clearing the whole of P comes to, as Slots_Of answers
   --  for a rule set naming P cleared alone.
   procedure Clear_Property (L : in out Rule_Slots; P : CSS_Property) is
      procedure Wipe (At_Part : Slot_Part) with Inline;
      procedure Wipe (At_Part : Slot_Part) is
      begin
         Put (L, (P, At_Part, Clear_Value, No_Value_Ref));
      end Wipe;
   begin
      Take_Out_All (L, P);
      case P is
         when Prop_Padding | Prop_Margin | Prop_Border_Width | Prop_Border_Color
            | Prop_Border_Style | Prop_Border_Radius | Prop_Grid_Area =>
            for Part in Slot_Part loop
               Wipe (Part);
            end loop;
         --  A gap axis is named as holding zero: Slots_Of says why.
         when Prop_Gap =>
            Put (L, (P, Gap_Row_Part, Set_Value, Intern (Zero_Length)));
            Put (L, (P, Gap_Column_Part, Set_Value, Intern (Zero_Length)));
         when Prop_Grid_Columns | Prop_Grid_Rows | Prop_Transform =>
            Wipe (First_Part);
            Wipe (Tracks_Part);
         when Prop_Overflow =>
            Put (L, (Prop_Overflow_X, First_Part, Clear_Value, No_Value_Ref));
            Put (L, (Prop_Overflow_Y, First_Part, Clear_Value, No_Value_Ref));
         when others =>
            Wipe (First_Part);
      end case;
   end Clear_Property;
   --  The one key, put straight, leaving the property's other parts.
   --  A gap axis is named as holding zero, on the terms Slots_Of states
   --  above.
   procedure Clear_Property
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part) is
   begin
      if P = Prop_Gap then
         Apply_Property (L, P, Part, Intern (Zero_Length));
      elsif Parted_Properties (P) or else P in Prop_Background_Image | Prop_Text_Decoration then
         Put (L, (P, Part, Clear_Value, No_Value_Ref));
      else
         Clear_Property (L, P);
      end if;
   end Clear_Property;

   ---------------------------------------------------------------------
   --  Merging and inheriting: two ordered lists, one walk
   ---------------------------------------------------------------------

   --  Override's slots merged into L where L stands: the union's size
   --  first, then both lists walked from their last slot, each slot
   --  written at its place in the union. A slot is never written below
   --  one of L's not yet read, so no second list is needed.
   procedure Merge_Slots (L : in out Rule_Slots; Over : Slot_List) is
      Union : Natural := 0;
   begin
      if Over'Length = 0 then
         return;
      end if;

      declare
         I : Positive := 1;
         J : Positive := Over'First;
      begin
         while I <= L.Count and then J <= Over'Last loop
            if Precedes (L.Items (I), Over (J)) then
               I := I + 1;
            elsif Precedes (Over (J), L.Items (I)) then
               J := J + 1;
            else
               I := I + 1;
               J := J + 1;
            end if;
            Union := Union + 1;
         end loop;
         Union := Union + (L.Count - I + 1) + (Over'Last - J + 1);
      end;

      declare
         K : Natural := Union;
         I : Natural := L.Count;
         J : Natural := Over'Last;
      begin
         while J >= Over'First loop
            if I >= 1 and then Precedes (Over (J), L.Items (I)) then
               L.Items (K) := L.Items (I);
               I := I - 1;
            elsif I >= 1 and then not Precedes (L.Items (I), Over (J)) then
               L.Items (K) := Over (J);
               I := I - 1;
               J := J - 1;
            else
               L.Items (K) := Over (J);
               J := J - 1;
            end if;
            K := K - 1;
         end loop;
      end;
      L.Count := Union;
   end Merge_Slots;

   procedure Merge_Into (L : in out Rule_Slots; Override : Rule_Slots) is
   begin
      Merge_Slots (L, Override.Items (1 .. Override.Count));
   end Merge_Into;

   function Merge (Base, Override : Rule_Slots) return Rule_Slots is
   begin
      return L : Rule_Slots := Base do
         Merge_Slots (L, Override.Items (1 .. Override.Count));
      end return;
   end Merge;

   --  Parent's slot under a key Child names too, where Child names it
   --  as inheriting it: color: currentcolor is inherit. Or Child's own,
   --  with a bolder or lighter weight stepped from Parent's.
   function Inherited
     (Parent, Child : Prop_Slot) return Prop_Slot is
     (if Child.Prop = Prop_Color
        and then Child.Op = Set_Value
        and then Color_Of (Child.Val) = C (Current_Color)
      then Parent
      elsif Child.Prop = Prop_Font_Weight
        and then Child.Op = Set_Value
        and then Parent.Op = Set_Value
      then (Child with delta
              Val => Intern (Computed_Weight
                               (Font_Weight_Of (Child.Val),
                                Computed_Weight (Font_Weight_Of (Parent.Val),
                                                 Default_Font_Weight))))
      else Child);

   --  Parent's inheritable slots merged under L's, in place, as
   --  Merge_Slots merges: the result's size first, then from the end.
   procedure Inherit_Slots (L : in out Rule_Slots; Parent : Slot_List) is
      Union : Natural := L.Count;
   begin
      declare
         I : Positive := 1;
         J : Positive := Parent'First;
      begin
         while J <= Parent'Last loop
            if I > L.Count or else Precedes (Parent (J), L.Items (I)) then
               if Inheritable_Properties (Parent (J).Prop) then
                  Union := Union + 1;
               end if;
               J := J + 1;
            elsif Precedes (L.Items (I), Parent (J)) then
               I := I + 1;
            else
               I := I + 1;
               J := J + 1;
            end if;
         end loop;
      end;

      declare
         K : Natural := Union;
         I : Natural := L.Count;
         J : Natural := Parent'Last;
      begin
         while J >= Parent'First loop
            if I >= 1 and then Precedes (Parent (J), L.Items (I)) then
               L.Items (K) := L.Items (I);
               I := I - 1;
               K := K - 1;
            elsif I >= 1 and then not Precedes (L.Items (I), Parent (J)) then
               L.Items (K) := Inherited (Parent (J), L.Items (I));
               I := I - 1;
               J := J - 1;
               K := K - 1;
            else
               if Inheritable_Properties (Parent (J).Prop) then
                  L.Items (K) := Parent (J);
                  K := K - 1;
               end if;
               J := J - 1;
            end if;
         end loop;
      end;
      L.Count := Union;
   end Inherit_Slots;

   procedure Inherit_Into (L : in out Rule_Slots; Parent : Rule_Slots) is
   begin
      Inherit_Slots (L, Parent.Items (1 .. Parent.Count));
   end Inherit_Into;

   function Inherit_From (Parent, Child : Rule_Slots) return Rule_Slots is
   begin
      return L : Rule_Slots := Child do
         Inherit_Slots (L, Parent.Items (1 .. Parent.Count));
      end return;
   end Inherit_From;

   --  The slot under one key, 0 for none.
   function Find (L : Slot_List; P : CSS_Property; Part : Slot_Part) return Natural is
   begin
      for I in L'Range loop
         if L (I).Prop = P and then L (I).Part = Part then
            return I;
         elsif L (I).Prop > P then
            return 0;
         end if;
      end loop;
      return 0;
   end Find;

   function State_Of
     (L : Rule_Slots; P : CSS_Property; Part : Slot_Part := First_Part)
      return Slot_State
   is
      I : constant Natural := Find (L.Items (1 .. L.Count), P, Part);
   begin
      return (if I = 0 then Absent
              elsif L.Items (I).Op = Clear_Value then Cleared
              else Valued);
   end State_Of;

   function Value_Of
     (L : Rule_Slots; P : CSS_Property; Part : Slot_Part := First_Part)
      return Value_Ref
   is
      I : constant Natural := Find (L.Items (1 .. L.Count), P, Part);
   begin
      return (if I = 0 then No_Value_Ref else L.Items (I).Val);
   end Value_Of;

   function Set_Properties (Slots : Slot_List) return CSS_Property_Set is
      Named : CSS_Property_Set := [others => False];
   begin
      for I in Slots'Range loop
         Named (Slots (I).Prop) := True;
      end loop;
      return Named;
   end Set_Properties;

   function Set_Properties (L : Rule_Slots) return CSS_Property_Set is
     (Set_Properties (L.Items (1 .. L.Count)));

   procedure Remove_Property (L : in out Rule_Slots; P : CSS_Property) is
   begin
      Take_Out_All (L, P);
   end Remove_Property;

   function Sets (L : Rule_Slots; P : CSS_Property) return Boolean is
     (for some I in 1 .. L.Count =>
        L.Items (I).Prop = P and then L.Items (I).Op = Set_Value);

   function Hash (L : Rule_Slots) return Ada.Containers.Hash_Type is
      H : Digest := Seed;
   begin
      for I in 1 .. L.Count loop
         H := Mix (H, CSS_Property'Pos (L.Items (I).Prop));
         H := Mix (H, Slot_Op'Pos (L.Items (I).Op));
         H := Mix (H, Digest (L.Items (I).Val));
      end loop;
      return H;
   end Hash;

   function Hash (S : Style_Rules) return Ada.Containers.Hash_Type is
     (Hash (Slots_Of (S)));

   ---------------------------------------------------------------------
   --  The store
   ---------------------------------------------------------------------

   type Slot_List_Access is access constant Slot_List;

   package Rules_Vectors is new Ada.Containers.Vectors
     (Positive, Slot_List_Access);

   Rules_Store : Rules_Vectors.Vector;

   package Rules_Handle_Vectors is new Ada.Containers.Vectors
     (Positive, Rules_Handle);

   function Same_Digest (H : Ada.Containers.Hash_Type)
     return Ada.Containers.Hash_Type is (H);

   --  Handles grouped by digest, so interning compares against a
   --  handful of candidates rather than the whole store.
   package Rules_Index_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Ada.Containers.Hash_Type,
      Element_Type    => Rules_Handle_Vectors.Vector,
      Hash            => Same_Digest,
      Equivalent_Keys => Ada.Containers."=",
      "="             => Rules_Handle_Vectors."=");

   Rules_Index : Rules_Index_Maps.Map;

   No_Slots : aliased constant Slot_List := [];

   Rule_Set_Count : Natural := 0;
   Rule_Set_Bytes : Natural := 0;

   function Interned_Rule_Sets return Natural is (Rule_Set_Count);
   function Interned_Rule_Bytes return Natural is (Rule_Set_Bytes);

   --  The stored slots in place. The address stays good for the life of
   --  the process.
   function Slot_Ref (H : Rules_Handle) return not null Slot_List_Access;

   function Slot_Ref (H : Rules_Handle) return not null Slot_List_Access is
   begin
      if H = Empty_Rules
        or else Natural (H) > Natural (Rules_Store.Length)
      then
         return No_Slots'Access;
      end if;
      return Rules_Store.Element (Positive (H));
   end Slot_Ref;

   function Slots_Of (H : Rules_Handle) return Rule_Slots is
      Stored_Slots : constant Slot_List_Access := Slot_Ref (H);
      L            : Rule_Slots;
   begin
      L.Count := Stored_Slots'Length;
      L.Items (1 .. L.Count) := Stored_Slots.all;
      return L;
   end Slots_Of;


   function Merge (Base : Rule_Slots; Override : Rules_Handle)
     return Rule_Slots is
   begin
      return L : Rule_Slots := Base do
         Merge_Slots (L, Slot_Ref (Override).all);
      end return;
   end Merge;

   procedure Merge_Into (L : in out Rule_Slots; Override : Rules_Handle) is
   begin
      Merge_Slots (L, Slot_Ref (Override).all);
   end Merge_Into;

   function Rules_Of (H : Rules_Handle) return Style_Rules is
     (Materialise (Slot_Ref (H).all));

   function Index (H : Rules_Handle) return Natural is (Natural (H));

   function Slot_Arena (E : Prop_Slot) return Value_Arena is
     (if Is_Stored (E.Val) then Ref_Arena (E.Val)
      elsif E.Op = Set_Value
       and then (E.Prop in Prop_Fill | Prop_Stroke | Prop_Stroke_Dasharray
                         | Prop_Border_Spacing
                         | Prop_Grid_Template_Areas
                 or else Is_Geometry (E))
      then Arenas.Arena_Of_Id (Payload (E.Val))
      else Global_Values);

   function Names_Other_Arena
     (Slots : Slot_List; Allowed : Value_Arena) return Boolean is
     (for some E of Slots =>
        Slot_Arena (E) /= Global_Values and then Slot_Arena (E) /= Allowed);

   --  The store holds rule sets for the life of the process, so one
   --  naming a value in an arena would outlive it.
   function Intern_Rules (L : Rule_Slots) return Rules_Handle is
   begin
      if L.Count = 0 then
         return Empty_Rules;
      end if;

      if Adi.Build_Profile.Is_Development
        and then Names_Other_Arena (L.Items (1 .. L.Count), Global_Values)
      then
         raise Program_Error with
           "Intern_Rules: a rule set naming a value in an arena";
      end if;

      declare
         Named    : constant Slot_List := L.Items (1 .. L.Count);
         Key      : constant Ada.Containers.Hash_Type := Hash (L);
         Bucket   : constant Rules_Index_Maps.Cursor := Rules_Index.Find (Key);
         Interned : Rules_Handle;
      begin
         if Rules_Index_Maps.Has_Element (Bucket) then
            for H of Rules_Index_Maps.Element (Bucket) loop
               if Rules_Store.Element (Positive (H)).all = Named then
                  return H;
               end if;
            end loop;
         end if;

         Rules_Store.Append (new Slot_List'(Named));
         Interned := Rules_Handle (Rules_Store.Length);
         Rule_Set_Count := Natural (Rules_Store.Length);
         Rule_Set_Bytes :=
           Rule_Set_Bytes
           + Named'Length * Prop_Slot'Max_Size_In_Storage_Elements;

         if Rules_Index_Maps.Has_Element (Bucket) then
            Rules_Index.Reference (Bucket).Append (Interned);
         else
            declare
               Fresh : Rules_Handle_Vectors.Vector;
            begin
               Fresh.Append (Interned);
               Rules_Index.Insert (Key, Fresh);
            end;
         end if;

         return Interned;
      end;
   end Intern_Rules;

   function Intern_Rules (S : Style_Rules) return Rules_Handle is
     (Intern_Rules (Slots_Of (S)));

   function Merge (Base, Override : Rules_Handle) return Rules_Handle is
     (Intern_Rules (Merge (Slots_Of (Base), Override)));

begin
   Arenas.Add_Release_Hook (Drop_Set'Access);
   if Adi.Build_Profile.Is_Development then
      Adi.Value_Arenas.Styles.Style_Arena := Style_Arena'Access;
   end if;
end Adi.CSS_Styles;
