--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Unchecked_Deallocation;
with Adi.Build_Profile;
with Adi.Slot_Pool.Refs;
with Adi.Value_Arenas.Styles;

package body Adi.Resolved_Styles is

   use Ada.Containers;

   package Arenas renames Adi.Value_Arenas;
   use type Arenas.Value_Arena;
   use type Adi.Value_Arenas.Styles.Style_Arena_Function;
   subtype Arena_Number is Arenas.Arena_Number;

   ---------------------------------------------------------------------------
   --  Storage
   ---------------------------------------------------------------------------

   --  Entries sit in fixed blocks so that an address stays put as the
   --  store grows, and so that an eviction returns the blocks to the
   --  free pool instead of to the allocator.
   Block_Size : constant := 128;

   type Style_Block is array (1 .. Block_Size) of aliased Resolved_Style;
   type Style_Block_Access is access Style_Block;

   package Block_Vectors is new Ada.Containers.Vectors
     (Positive, Style_Block_Access);

   --  A region's blocks double from 4 entries to Block_Size, then
   --  stay at it, so a document of a few styles holds a few cells, not
   --  a whole block: five small blocks of 4, 8, 16, 32 and 64 entries,
   --  then blocks of the store's type. Entries never move, so an address
   --  stands for the region's life.
   type Small_1 is array (0 .. 3) of aliased Resolved_Style;
   type Small_2 is array (0 .. 7) of aliased Resolved_Style;
   type Small_3 is array (0 .. 15) of aliased Resolved_Style;
   type Small_4 is array (0 .. 31) of aliased Resolved_Style;
   type Small_5 is array (0 .. 63) of aliased Resolved_Style;
   type Small_1_Access is access Small_1;
   type Small_2_Access is access Small_2;
   type Small_3_Access is access Small_3;
   type Small_4_Access is access Small_4;
   type Small_5_Access is access Small_5;

   --  The entries the small blocks hold, and where each starts.
   Small_Blocks : constant := 5;
   Small_Total  : constant := 124;
   Start_2 : constant := 4;
   Start_3 : constant := 12;
   Start_4 : constant := 28;
   Start_5 : constant := 60;

   pragma Compile_Time_Error
     (Start_5 + 64 /= Small_Total or else 2 * 64 /= Block_Size,
      "a region's small blocks must double up to Block_Size");

   --  The entries a region's first N small blocks hold.
   function Small_Capacity (N : Natural) return Natural is
     (case N is when 0 => 0, when 1 => Start_2, when 2 => Start_3,
                when 3 => Start_4, when 4 => Start_5, when others => Small_Total)
   with Pre => N <= Small_Blocks;

   --  Where a scratch handle starts. The store cannot reach it.
   Scratch_Base : constant := 16#0100_0000#;

   pragma Compile_Time_Error
     (Scratch_Base <= Cap_Entries,
      "the scratch range overlaps the store's own index range");

   --  Where a region handle starts: its index is a local id
   --  (Adi.Value_Arenas), the arena's number in bits 29..20 and the
   --  entry's index in the region in bits 19..0; its Gen is the
   --  region's serial.
   Region_Base : constant := Arenas.Local_Bit;

   pragma Compile_Time_Error
     (Region_Base <= Scratch_Base + 2 * Scratch_Slots,
      "the region range overlaps the scratch range");

   --  Indexes grouped by hash, so interning probes a handful of
   --  candidates instead of the whole store.
   package Index_Vectors is new Ada.Containers.Vectors (Positive, Positive);

   function Same_Hash (H : Hash_Type) return Hash_Type is (H);

   package Index_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Hash_Type,
      Element_Type    => Index_Vectors.Vector,
      Hash            => Same_Hash,
      Equivalent_Keys => Ada.Containers."=",
      "="             => Index_Vectors."=");

   --  The layout projection of each entry, as an index into the same
   --  set. Zero while the entry is being filled in; a region's entry
   --  holds Unprojected until Layout_Of first asks for it.
   package Layout_Vectors is new Ada.Containers.Vectors (Positive, Natural);

   --  A set of entries, hash-consed, each with its layout projection in
   --  the same set: the store, or an arena's region.
   type Style_Set is limited record
      --  The store's blocks; a region's past its small ones.
      Blocks       : Block_Vectors.Vector;
      --  A region's small blocks, made as it grows (Small_Count of them).
      Small_Count  : Natural := 0;
      Cells_1      : Small_1_Access;
      Cells_2      : Small_2_Access;
      Cells_3      : Small_3_Access;
      Cells_4      : Small_4_Access;
      Cells_5      : Small_5_Access;
      --  Entries the set holds, which Scratch_Pool.Held does not name:
      --  see the rule against a use clause on the instantiation.
      Held         : Natural := 0;
      --  What a handle into the set carries in Resolved_Handle.Gen: the
      --  store's generation, a region's serial.
      Gen          : Natural := 1;
      Index        : Index_Maps.Map;
      Layout_Index : Layout_Vectors.Vector;
      --  The region's arena, and what a handle's index adds to the
      --  entry's: Global_Values and zero for the store.
      Arena        : Arenas.Value_Arena := Arenas.Global_Values;
      Base         : Natural := 0;
   end record;

   type Style_Set_Access is access Style_Set;

   procedure Free is new Ada.Unchecked_Deallocation (Style_Set, Style_Set_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Style_Block, Style_Block_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Small_1, Small_1_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Small_2, Small_2_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Small_3, Small_3_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Small_4, Small_4_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Small_5, Small_5_Access);

   --  The store: a package-level set, its components static data.
   Global : Style_Set;

   --  The regions by arena number, null where an arena holds none. A
   --  region is made the first time something is interned into its
   --  arena, freed as the arena is released (Drop_Region), and takes a
   --  serial no region took before, so a handle kept from a region gone
   --  reads as the default style, its number taken again or not.
   Regions       : array (Arena_Number) of Style_Set_Access;
   Region_Serial : Natural := 0;

   --  The regions allocated and not yet freed, and the cells of their
   --  blocks: counted where they are allocated and where they are freed.
   Live_Regions, Live_Region_Cells : Natural := 0;

   function Allocated_Regions return Natural is (Live_Regions);
   function Allocated_Region_Cells return Natural is (Live_Region_Cells);

   --  Lower_Cap's cap; zero for none.
   Lowered_Cap : Natural := 0;

   --  The cap Collect clears the store at.
   function Cap return Natural is
     (if Adi.Build_Profile.Is_Development and then Lowered_Cap /= 0
      then Lowered_Cap else Cap_Entries);

   Default_Style : aliased constant Resolved_Style := (others => <>);

   --  The cells in place. A scratch handle is read and written where it
   --  sits, so neither costs a copy of the pair.
   package Scratch_Refs is new Scratch_Pool.Refs;

   function Cells_Of (S : Scratch_Slot) return Scratch_Refs.Const_Access is
     (Scratch_Refs.Ref (Scratch_Pool.Slot (S)));

   function Writable_Cells_Of (S : Scratch_Slot)
     return Scratch_Refs.Var_Access
   is (Scratch_Refs.Mutable (Scratch_Pool.Slot (S)));

   ---------------------------------------------------------------------------
   --  Hash
   ---------------------------------------------------------------------------

   --  A hash over a subset of the record: every component it reads is
   --  read the same way for equal values, which is all equality asks of
   --  it. Variant components are reached through their discriminant, so
   --  no indeterminate byte is ever touched. The steps themselves are
   --  Adi.CSS_Styles.Value_Hash's, shared with the rule-set store.

   use Adi.CSS_Styles.Value_Hash;

   function Hash (S : Resolved_Style) return Hash_Type is
      H : Hash_Type := 16#811C_9DC5#;
   begin
      H := Add (H, S.Color);
      H := Add (H, S.Background_Color);
      H := Mix (H, Background_Image_Kind'Pos (S.Background_Image.Kind));
      H := Mix (H, Hash_Type (S.Background_Geometry));
      H := Add (H, S.Border_Radius);
      H := Add (H, S.Border_Width);
      H := Add (H, S.Border_Color);
      H := Add (H, S.Border_Style);
      H := Add (H, S.Outline_Width);
      H := Add (H, S.Outline_Color);
      H := Mix (H, Outline_Style_Kind'Pos (S.Outline_Style));
      H := Add (H, S.Outline_Offset);
      H := Add (H, S.Padding);
      for E in Edge loop
         H := Add (H, S.Margin (E));
      end loop;
      H := Add (H, S.Width);
      H := Add (H, S.Height);
      H := Add (H, S.Min_Width);
      H := Add (H, S.Max_Width);
      H := Add (H, S.Min_Height);
      H := Add (H, S.Max_Height);
      H := Mix (H, Hash_Type (S.Font_Family));
      H := Add (H, S.Font_Size);
      H := Mix (H, Font_Weight_Value'Pos (S.Font_Weight));
      H := Mix (H, Font_Style_Value'Pos (S.Font_Style));
      H := Mix (H, Text_Align_Value'Pos (S.Text_Align));
      H := Mix (H, Vertical_Align_Value'Pos (S.Vertical_Align));
      H := Mix (H, Text_Decoration_Value'Pos (S.Text_Decoration));
      H := Mix (H, List_Style_Type_Kind'Pos (S.List_Style_Type.Kind));
      H := Mix (H, List_Style_Image_Kind'Pos (S.List_Style_Image.Kind));
      H := Mix (H, List_Style_Position_Value'Pos (S.List_Style_Position));
      H := Mix (H, White_Space_Value'Pos (S.White_Space));
      H := Mix (H, Direction_Value'Pos (S.Direction));
      H := Mix (H, Unicode_Bidi_Value'Pos (S.Unicode_Bidi));
      H := Mix (H, Text_Overflow_Value'Pos (S.Text_Overflow));
      H := Mix (H, Text_Wrap_Mode_Value'Pos (S.Text_Wrap_Mode));
      H := Add (H, S.Line_Height);
      H := Mix (H, Display_Value'Pos (S.Display));
      H := Mix (H, Position_Value'Pos (S.Position));
      H := Add (H, S.Top);
      H := Add (H, S.Right);
      H := Add (H, S.Bottom);
      H := Add (H, S.Left);
      H := Mix (H, Overflow_Value'Pos (S.Overflow_X));
      H := Mix (H, Overflow_Value'Pos (S.Overflow_Y));
      H := Mix (H, Visibility_Value'Pos (S.Visibility));
      H := Mix (H, Float_Kind'Pos (S.Float_Mode));
      H := Mix (H, Clear_Kind'Pos (S.Clear_Mode));
      H := Mix (H, Content_Kind'Pos (S.Content.Kind));
      H := Mix (H, Num (Float (S.Opacity)));
      if S.Translation /= No_Value_Ref then
         H := Add (H, Box_Of (S.Translation));
      end if;
      H := Mix (H, Hash_Type (S.Decorations));
      H := Mix (H, Cursor_Value'Pos (S.Cursor));
      H := Add (H, S.Box_Shadow);
      H := Mix (H, Object_Fit_Value'Pos (S.Object_Fit));
      H := Add (H, S.Object_Position);
      H := Mix (H, Flex_Direction_Value'Pos (S.Flex_Direction));
      H := Mix (H, Flex_Wrap_Value'Pos (S.Flex_Wrap));
      H := Mix (H, Justify_Content_Value'Pos (S.Justify_Content));
      H := Mix (H, Align_Items_Value'Pos (S.Align_Items));
      H := Mix (H, Align_Content_Value'Pos (S.Align_Content));
      H := Add (H, S.Gap);
      H := Mix (H, Hash_Type (S.Grid_Columns));
      H := Mix (H, Hash_Type (S.Grid_Rows));
      H := Mix (H, Hash_Type (S.Column_Tracks));
      H := Mix (H, Hash_Type (S.Row_Tracks));
      H := Mix (H, Align_Self_Value'Pos (S.Align_Self));
      H := Mix (H, Num (Float (S.Flex_Grow)));
      H := Mix (H, Num (Float (S.Flex_Shrink)));
      H := Add (H, S.Flex_Basis);
      H := Mix (H, Hash_Type (Integer (S.Order) mod 2 ** 24));
      H := Mix (H, Hash_Type (S.Grid_Column));
      H := Mix (H, Hash_Type (S.Grid_Row));
      H := Mix (H, Hash_Type (S.Grid_Column_Span));
      H := Mix (H, Hash_Type (S.Grid_Row_Span));
      H := Mix (H, Hash_Type (S.Grid_Lines));
      H := Mix (H, Hash_Type (S.Grid_Template_Areas.Template));
      H := Mix (H, Hash_Type (S.Fill));
      H := Mix (H, Hash_Type (S.Stroke));
      H := Add (H, S.Stroke_Width);
      H := Mix (H, Num (Float (S.Fill_Opacity)));
      H := Mix (H, Num (Float (S.Stroke_Opacity)));
      H := Mix (H, Fill_Rule_Value'Pos (S.Fill_Rule));
      H := Mix (H, Stroke_Linecap_Value'Pos (S.Stroke_Linecap));
      H := Mix (H, Stroke_Linejoin_Value'Pos (S.Stroke_Linejoin));
      H := Mix (H, Hash_Type (S.Stroke_Dasharray));
      H := Add (H, S.Stroke_Dashoffset);
      H := Mix (H, Num (Float (S.Stroke_Miterlimit)));
      H := Mix (H, Border_Collapse_Value'Pos (S.Border_Collapse));
      H := Mix (H, Hash_Type (S.Border_Spacing));
      H := Mix (H, Caption_Side_Value'Pos (S.Caption_Side));
      H := Mix (H, Overflow_Wrap_Value'Pos (S.Overflow_Wrap));
      H := Mix (H, Box_Sizing_Value'Pos (S.Box_Sizing));
      H := Mix (H, Hash_Type (Integer (S.Z_Index) mod 2 ** 24));
      H := Add (H, S.Transition);
      return H;
   end Hash;

   ---------------------------------------------------------------------------
   --  Cells
   ---------------------------------------------------------------------------

   function Block_Of (I : Positive) return Positive is
     (1 + (I - 1) / Block_Size);

   function Slot_Of (I : Positive) return Positive is
     (1 + (I - 1) mod Block_Size);

   function Store_Cell (Set : Style_Set; I : Positive) return not null access Resolved_Style is
     (Set.Blocks.Element (Block_Of (I)) (Slot_Of (I))'Access);

   function Const_Store_Cell (Set : Style_Set; I : Positive) return not null Const_Style_Access is
     (Set.Blocks.Element (Block_Of (I)) (Slot_Of (I))'Access);

   --  A region's entry I: in a small block, else in the blocks past
   --  them, laid out as the store's.
   function Region_Cell (Set : Style_Set; I : Positive) return not null access Resolved_Style
   with Inline;

   function Region_Cell (Set : Style_Set; I : Positive) return not null access Resolved_Style is
   begin
      if I > Small_Total then
         return Store_Cell (Set, I - Small_Total);
      elsif I > Start_5 then
         return Set.Cells_5 (I - Start_5 - 1)'Access;
      elsif I > Start_4 then
         return Set.Cells_4 (I - Start_4 - 1)'Access;
      elsif I > Start_3 then
         return Set.Cells_3 (I - Start_3 - 1)'Access;
      elsif I > Start_2 then
         return Set.Cells_2 (I - Start_2 - 1)'Access;
      else
         return Set.Cells_1 (I - 1)'Access;
      end if;
   end Region_Cell;

   function Cell (Set : Style_Set; I : Positive) return not null access Resolved_Style is
     (if Set.Base = 0 then Store_Cell (Set, I) else Region_Cell (Set, I));

   function Const_Cell (Set : Style_Set; I : Positive) return not null Const_Style_Access is
     (if Set.Base = 0 then Const_Store_Cell (Set, I)
      else Const_Style_Access (Region_Cell (Set, I)));

   function Handle_Of (Set : Style_Set; I : Natural) return Resolved_Handle is
     (if I = 0 then Default_Handle else (Index => Set.Base + I, Gen => Set.Gen));

   --  The region a region handle names, while it still holds the entry;
   --  null for one released, or taken again since (its serial moved).
   function Region_Of (H : Resolved_Handle) return Style_Set_Access
   with Inline;

   function Region_Of (H : Resolved_Handle) return Style_Set_Access is
      A : constant Arenas.Value_Arena := Arenas.Arena_Of_Id (H.Index);
   begin
      if A in Arena_Number then
         declare
            Set : constant Style_Set_Access := Regions (A);
         begin
            if Set /= null
              and then Set.Gen = H.Gen
              and then Arenas.Local_Index (H.Index) in 1 .. Set.Held
            then
               return Set;
            end if;
         end;
      end if;
      return null;
   end Region_Of;

   function Region_Ref (H : Resolved_Handle) return not null Const_Style_Access
   with No_Inline;

   function Region_Ref (H : Resolved_Handle) return not null Const_Style_Access is
      Set : constant Style_Set_Access := Region_Of (H);
   begin
      if Set = null then
         return Default_Style'Access;
      end if;
      return Const_Style_Access (Region_Cell (Set.all, Arenas.Local_Index (H.Index)));
   end Region_Ref;

   --  A scratch handle splits into the slot it names and which of the
   --  slot's two cells. The pool answers a slot released since, or
   --  handed out again since, as absent.
   function Scratch_Of (H : Resolved_Handle) return Scratch_Slot is
     (Named (Ordinal => 1 + (H.Index - Scratch_Base - 1) / 2,
             Serial  => H.Gen));

   function Which_Cell (H : Resolved_Handle) return Positive is
     (1 + (H.Index - Scratch_Base - 1) mod 2);

   function Ref (H : Resolved_Handle) return not null Const_Style_Access is
      use type Scratch_Refs.Const_Access;
   begin
      if H.Index = 0 then
         return Default_Style'Access;

      elsif H.Index > Scratch_Base then
         if H.Index >= Region_Base then
            return Region_Ref (H);
         end if;
         declare
            Cells : constant Scratch_Refs.Const_Access :=
              Cells_Of (Scratch_Of (H));
         begin
            if Cells = null then
               return Default_Style'Access;
            end if;
            return Cells (Which_Cell (H))'Access;
         end;

      elsif H.Gen = Global.Gen and then H.Index <= Global.Held then
         return Const_Store_Cell (Global, H.Index);

      else
         return Default_Style'Access;
      end if;
   end Ref;

   function Value (H : Resolved_Handle) return Resolved_Style is (Ref (H).all);

   function Is_Held (H : Resolved_Handle) return Boolean is
   begin
      if H.Index = 0 then
         return True;
      elsif H.Index > Scratch_Base then
         if H.Index >= Region_Base then
            return Region_Of (H) /= null;
         end if;
         return Live (Scratch_Of (H));
      else
         return H.Gen = Global.Gen and then H.Index <= Global.Held;
      end if;
   end Is_Held;

   ---------------------------------------------------------------------------
   --  Interning
   ---------------------------------------------------------------------------

   function Layout_Projection (S : Resolved_Style) return Resolved_Style is
   begin
      return Result : Resolved_Style := Default_Style do
         for P in CSS_Property loop
            if Layout_Affecting_Properties (P) then
               Copy_Property (P, S, Result);
            end if;
         end loop;
      end return;
   end Layout_Projection;

   procedure Evict (Set : in out Style_Set) is
   begin
      Set.Held := 0;
      Set.Index.Clear;
      Set.Layout_Index.Clear;
      Set.Gen := Set.Gen + 1;
   end Evict;

   function Probe (Set : Style_Set; Key : Hash_Type; S : Resolved_Style) return Natural is
      Bucket : constant Index_Maps.Cursor := Set.Index.Find (Key);
   begin
      if Index_Maps.Has_Element (Bucket) then
         for I of Index_Maps.Element (Bucket) loop
            if Const_Cell (Set, I).all = S then
               return I;
            end if;
         end loop;
      end if;
      return 0;
   end Probe;

   procedure Record_Index (Set : in out Style_Set; Key : Hash_Type; I : Positive) is
      Bucket : constant Index_Maps.Cursor := Set.Index.Find (Key);
   begin
      if Index_Maps.Has_Element (Bucket) then
         Set.Index.Reference (Bucket).Append (I);
      else
         declare
            Fresh : Index_Vectors.Vector;
         begin
            Fresh.Append (I);
            Set.Index.Insert (Key, Fresh);
         end;
      end if;
   end Record_Index;

   --  What Intern_In answers for a new entry a region's budget refuses.
   Refused : constant Natural := Natural'Last;

   --  A region entry's layout index until Layout_Of first asks for it.
   Unprojected : constant Natural := Natural'Last;

   --  The index of the entry of Set equal to S, added when new; zero for
   --  the default style. Interning never clears. Collect is the one
   --  place a slot changes hands, so a handle stays good from the call
   --  that minted it until the next Collect, and the entry and the
   --  layout projection behind it can both be appended without a clear
   --  landing between them. A region charges a new entry to its arena's
   --  budget (Arenas.Take), Refused past it, and leaves its projection
   --  to the first Layout_Of (Region_Layout_Of); the store projects at
   --  once.
   function Intern_In (Set : in out Style_Set; S : Resolved_Style) return Natural is
   begin
      if S = Default_Style then
         return 0;
      end if;

      declare
         Key : constant Hash_Type := Hash (S);
         Hit : constant Natural := Probe (Set, Key, S);
      begin
         if Hit /= 0 then
            return Hit;
         end if;

         if Set.Base /= 0
           and then not Arenas.Take (Set.Arena, Set.Held, Region_Entry_Bytes)
         then
            return Refused;
         end if;

         Set.Held := Set.Held + 1;
         if Set.Base = 0 then
            while Set.Blocks.Length * Block_Size < Count_Type (Set.Held) loop
               Set.Blocks.Append (new Style_Block);
            end loop;
         else
            if Set.Held > Small_Total then
               while Small_Total + Set.Blocks.Length * Block_Size < Count_Type (Set.Held) loop
                  Set.Blocks.Append (new Style_Block);
                  Live_Region_Cells := Live_Region_Cells + Block_Size;
               end loop;
            elsif Set.Held > Small_Capacity (Set.Small_Count) then
               case Set.Small_Count is
                  when 0      => Set.Cells_1 := new Small_1;
                  when 1      => Set.Cells_2 := new Small_2;
                  when 2      => Set.Cells_3 := new Small_3;
                  when 3      => Set.Cells_4 := new Small_4;
                  when others => Set.Cells_5 := new Small_5;
               end case;
               Live_Region_Cells := Live_Region_Cells
                 + Small_Capacity (Set.Small_Count + 1) - Small_Capacity (Set.Small_Count);
               Set.Small_Count := Set.Small_Count + 1;
            end if;
         end if;

         declare
            Mine : constant Positive := Set.Held;
         begin
            Cell (Set, Mine).all := S;
            Set.Layout_Index.Append (0);
            Record_Index (Set, Key, Mine);

            if Set.Base /= 0 then
               --  A region's projection waits for Layout_Of.
               Set.Layout_Index.Replace_Element (Mine, Unprojected);
               Arenas.Count_Resolved
                 (Set.Arena, Set.Held,
                  (Small_Capacity (Set.Small_Count) + Natural (Set.Blocks.Length) * Block_Size)
                  * Resolved_Style'Max_Size_In_Storage_Elements);
               return Mine;
            end if;

            Set.Layout_Index.Replace_Element
              (Mine, Intern_In (Set, Layout_Projection (S)));

            return Mine;
         end;
      end;
   end Intern_In;

   --  S interned into the store, which outlives every arena: in a
   --  development build, a style naming an arena's value is refused
   --  there (Program_Error), as Adi.CSS_Styles refuses a rule set naming
   --  one. Such a style is a document's, interned outside its document's
   --  write scope.
   function Intern_Global (S : Resolved_Style) return Resolved_Handle is
   begin
      if Adi.Build_Profile.Is_Development
        and then Adi.Value_Arenas.Styles.Style_Arena /= null
        and then Adi.Value_Arenas.Styles.Style_Arena (S) /= Arenas.Global_Values
      then
         raise Program_Error with
           "Adi.Resolved_Styles: the store takes a style naming an arena's value";
      end if;
      declare
         I : constant Natural := Intern_In (Global, S);
      begin
         return (if I = 0 then Default_Handle else (Index => I, Gen => Global.Gen));
      end;
   end Intern_Global;

   --  Arena A's region, made the first time; null for an arena not open.
   function Region_For (A : Arena_Number) return Style_Set_Access is
   begin
      if Regions (A) = null and then Arenas.Is_Open (A) then
         Region_Serial := (if Region_Serial = Natural'Last then 1 else Region_Serial + 1);
         Regions (A) := new Style_Set;
         Live_Regions := Live_Regions + 1;
         Regions (A).Gen := Region_Serial;
         Regions (A).Arena := A;
         Regions (A).Base := Arenas.Local_Id (A, 0);
      end if;
      return Regions (A);
   end Region_For;

   function Intern_In
     (Arena : Adi.Value_Arenas.Value_Arena; S : Resolved_Style) return Resolved_Handle is
   begin
      if Arena not in Arena_Number then
         return Intern_Global (S);
      end if;
      declare
         Set : constant Style_Set_Access := Region_For (Arena);
         I   : Natural;
      begin
         if Set = null then
            return Default_Handle;
         end if;
         I := Intern_In (Set.all, S);
         return (if I = Refused then Default_Handle else Handle_Of (Set.all, I));
      end;
   end Intern_In;

   --  Where the value write scope says: the region of the arena it
   --  names, else the store.
   function Intern (S : Resolved_Style) return Resolved_Handle is
     (Intern_In (Arenas.Target, S));

   --  Arena A's region freed as A is released (Arenas' release hook). Its
   --  number is free already, and the region's serial goes with it, so
   --  whatever freeing it meets -- a container a failure left busy --
   --  what named it reads as the default style.
   procedure Drop_Region (A : Arena_Number) is
      Set : Style_Set_Access := Regions (A);
   begin
      Regions (A) := null;
      if Set /= null then
         --  Each block counted out as it is freed.
         Free (Set.Cells_1);
         Free (Set.Cells_2);
         Free (Set.Cells_3);
         Free (Set.Cells_4);
         Free (Set.Cells_5);
         Live_Region_Cells := Live_Region_Cells - Small_Capacity (Set.Small_Count);
         for I in 1 .. Natural (Set.Blocks.Length) loop
            declare
               B : Style_Block_Access := Set.Blocks.Element (I);
            begin
               Free (B);
               Live_Region_Cells := Live_Region_Cells - Block_Size;
            end;
         end loop;
         Free (Set);
         Live_Regions := Live_Regions - 1;
      end if;
   exception
      when others =>
         null;
   end Drop_Region;

   procedure Collect is
   begin
      if Global.Held >= Cap then
         Evict (Global);
      end if;
   end Collect;

   procedure Lower_Cap (Entries : Natural) is
   begin
      Lowered_Cap := Entries;
   end Lower_Cap;

   function Region_Layout_Of (H : Resolved_Handle) return Resolved_Handle
   with No_Inline;

   --  A region entry's projection, interned into the region the first
   --  time it is asked for and kept: charged then, and when the budget
   --  refuses it the entry is its own projection, so a layout comparison
   --  through it reports a difference rather than missing one.
   function Region_Layout_Of (H : Resolved_Handle) return Resolved_Handle is
      Set : constant Style_Set_Access := Region_Of (H);
      I   : Positive;
   begin
      if Set = null then
         return Default_Handle;
      end if;
      I := Arenas.Local_Index (H.Index);
      if Set.Layout_Index.Element (I) = Unprojected then
         declare
            Projection : constant Natural :=
              Intern_In (Set.all, Layout_Projection (Region_Cell (Set.all, I).all));
         begin
            Set.Layout_Index.Replace_Element
              (I, (if Projection = Refused then I else Projection));
         end;
      end if;
      return Handle_Of (Set.all, Set.Layout_Index.Element (I));
   end Region_Layout_Of;

   function Layout_Of (H : Resolved_Handle) return Resolved_Handle is
   begin
      if H.Index = 0
        or else H.Index > Scratch_Base
        or else H.Gen /= Global.Gen
        or else H.Index > Global.Held
      then
         if H.Index >= Region_Base then
            return Region_Layout_Of (H);
         end if;
         return Default_Handle;
      end if;
      declare
         Projection : constant Natural := Global.Layout_Index.Element (H.Index);
      begin
         return (Index => Projection,
                 Gen   => (if Projection = 0 then 0 else Global.Gen));
      end;
   end Layout_Of;

   ---------------------------------------------------------------------------
   --  Lifetime
   ---------------------------------------------------------------------------

   function Generation return Natural is (Global.Gen);
   function Entry_Count return Natural is (Global.Held);

   function Entry_Cap return Natural is (Cap);

   function Entry_Bytes return Natural is
     (Natural (Global.Blocks.Length)
      * (Style_Block'Max_Size_In_Storage_Elements));

   ---------------------------------------------------------------------------
   --  Animation scratch
   ---------------------------------------------------------------------------

   function Acquire_Scratch return Scratch_Slot is (Acquire);

   procedure Release_Scratch (S : in out Scratch_Slot) is
   begin
      Release (S);
   end Release_Scratch;

   function Held_Scratch return Natural is (Scratch_Pool.Held);

   --  The two cells of a slot take consecutive indexes above
   --  Scratch_Base, and the slot's serial rides in Gen.
   function From_Cell (S : Scratch_Slot) return Resolved_Handle is
     (if Ordinal (S) /= 0
      then (Index => Scratch_Base + 2 * (Ordinal (S) - 1) + 1,
            Gen   => Serial (S))
      else Default_Handle);

   function Current_Cell (S : Scratch_Slot) return Resolved_Handle is
     (if Ordinal (S) /= 0
      then (Index => Scratch_Base + 2 * (Ordinal (S) - 1) + 2,
            Gen   => Serial (S))
      else Default_Handle);

   procedure Write (H : Resolved_Handle; S : Resolved_Style) is
      use type Scratch_Refs.Var_Access;
   begin
      --  A store or region handle is canonical.
      if H.Index <= Scratch_Base or else H.Index >= Region_Base then
         return;
      end if;

      declare
         Cells : constant Scratch_Refs.Var_Access :=
           Writable_Cells_Of (Scratch_Of (H));
      begin
         if Cells /= null then
            Cells (Which_Cell (H)) := S;
         end if;
      end;
   end Write;

begin
   Arenas.Add_Release_Hook (Drop_Region'Access);
end Adi.Resolved_Styles;
