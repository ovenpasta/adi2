--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Text_IO; use Ada.Text_IO;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.CSS_Styles.Testing;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.Resolved_Styles.Testing;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box; use Adi.Widget.Box;
with Adi.Widget.Html_View;
use type Adi.Widget.Html_View.Html_View_Handle;
with Adi.Widget.Testing;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with Test_Support; use Test_Support;

--  Resolved styles live once, in one store, and every holder keeps a
--  handle into it. The store evicts, so what a holder does with a
--  handle taken before an eviction is the question this test settles,
--  along with the ceiling the animation scratch pool puts on the
--  per-frame styles a transition mints, and how a document's region
--  holds, refuses and frees its styles. Eviction is exercised in a
--  development build, the one that honours a lowered cap; another says
--  so for each eviction section it skips.
procedure Resolved_Store_Test is

   function Coloured (R, G, B : Natural) return Resolved_Style is
      Result : Resolved_Style := (others => <>);
   begin
      Result.Background_Color := RGB (R, G, B);
      return Result;
   end Coloured;

   function Ordered (N : Integer) return Resolved_Style is
      Result : Resolved_Style := (others => <>);
   begin
      Result.Order := Order_Value (N);
      return Result;
   end Ordered;

   --  Enough distinct styles to reach a lowered cap several times over,
   --  with the Collect between them that a frame loop supplies.
   procedure Fill (Count : Positive) is
      Ignored : Resolved_Handle;
   begin
      for I in 1 .. Count loop
         Ignored := Intern (Ordered (I));
         Collect;
      end loop;
   end Fill;

   ---------------------------------------------------------------------
   --  Interning
   ---------------------------------------------------------------------

   procedure Test_Interning_Is_Canonical is
      A : constant Resolved_Handle := Intern (Coloured (10, 20, 30));
      B : constant Resolved_Handle := Intern (Coloured (10, 20, 30));
      C : constant Resolved_Handle := Intern (Coloured (10, 20, 31));
      Held : constant Natural := Entry_Count;
      D : constant Resolved_Handle := Intern (Coloured (10, 20, 30));
   begin
      Section ("interning is canonical");

      Assert (A = B, "two equal styles take one handle");
      Assert (A /= C, "two different styles take different handles");
      Assert (Value (A) = Coloured (10, 20, 30),
              "the handle reads back the value that was stored");
      Assert (Ref (A).Background_Color = RGB (10, 20, 30),
              "and a component reads in place");
      Assert (D = A and then Entry_Count = Held,
              "interning an equal style again stores nothing further");
   end Test_Interning_Is_Canonical;

   procedure Test_Default_Handle is
      Empty : constant Resolved_Style := (others => <>);
   begin
      Section ("the default handle");

      Assert (Value (Default_Handle) = Empty,
              "the default handle carries the default style");
      Assert (Intern (Empty) = Default_Handle,
              "and interning the default style answers with it");
      Assert (Resolve (Empty_Style) = Empty,
              "a style with nothing set resolves to the same value, so "
              & "one handle serves both");
      Assert (Is_Held (Default_Handle),
              "the default handle is always answerable");
      Assert (Layout_Of (Default_Handle) = Layout_Of (Default_Handle),
              "and its layout projection is stable");
   end Test_Default_Handle;

   procedure Test_Layout_Handle is
      Plain     : constant Resolved_Style := Coloured (1, 2, 3);
      Repainted : Resolved_Style := Plain;
      Relaid    : Resolved_Style := Plain;
   begin
      Section ("the layout handle separates repaint from re-layout");

      Repainted.Background_Color := RGB (4, 5, 6);
      Relaid.Padding := CSS_Box (Px (11.0));

      Assert (not Adi.Resolved_Styles.Layout_Affecting_Diff
                    (Intern (Plain), Intern (Repainted)),
              "a colour change leaves the layout handle alone");
      Assert (Adi.Resolved_Styles.Layout_Affecting_Diff
                (Intern (Plain), Intern (Relaid)),
              "a padding change moves it");
      Assert (Layout_Of (Intern (Plain)) = Layout_Of (Intern (Repainted)),
              "two styles with equal layout inputs share one layout handle");
      Assert (Layout_Projection (Plain) = Layout_Projection (Repainted),
              "which is the projection they share");
      Assert (Layout_Projection (Plain).Background_Color
                = Resolved_Style'(others => <>).Background_Color,
              "the projection drops what layout does not read");
   end Test_Layout_Handle;

   ---------------------------------------------------------------------
   --  Eviction
   ---------------------------------------------------------------------

   --  Eviction needs the store's cap lowered, which a development build
   --  alone honours (Adi.Resolved_Styles.Testing.Cap_Lowers).
   procedure Skip_Eviction is
   begin
      Put_Line ("  skipped: the store's cap is lowered in development builds alone");
   end Skip_Eviction;

   procedure Test_Eviction_Invalidates_Old_Handles is
      Cap   : constant Positive := 64;
      Kept  : Resolved_Handle;
      Gen   : Natural;
   begin
      Section ("an eviction with handles outstanding");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      Kept := Intern (Coloured (200, 201, 202));
      Gen := Generation;

      Assert (Is_Held (Kept), "a fresh handle is answerable");

      Fill (4 * Cap);

      Assert (Generation > Gen, "the store clears at its cap");
      Assert (not Is_Held (Kept),
              "a handle taken before the clear is no longer held");
      Assert (Value (Kept) = Resolved_Style'(others => <>),
              "and reads as the default style rather than as another "
              & "entry's value");
      --  A Collect acts on the cap rather than the intern that crossed
      --  it, so the store stands at most one style and its projection
      --  past the line.
      Assert (Entry_Count <= Cap + 2,
              "the store stays at its cap");

      declare
         Again : constant Resolved_Handle := Intern (Coloured (200, 201, 202));
      begin
         Assert (Is_Held (Again) and then Value (Again).Background_Color
                   = RGB (200, 201, 202),
                 "interning the same style again answers with a live handle");
         Assert (Again /= Kept,
                 "which the stale handle does not compare equal to");
      end;

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Eviction_Invalidates_Old_Handles;

   --  A style and the layout projection behind it are two entries, and
   --  the cap falls between them at some point in every fill. A clear
   --  taken between the two would hand back a handle naming the
   --  projection rather than the style.
   procedure Test_Interning_Across_The_Cap is
      Cap : constant Positive := 16;

      --  One layout-affecting property and one that only repaints, so
      --  the projection is a distinct value the store has to hold too.
      function Pair (N : Natural) return Resolved_Style is
         Result : Resolved_Style := (others => <>);
      begin
         Result.Background_Color := RGB (N mod 256, 1, 2);
         Result.Order := Order_Value (N);
         return Result;
      end Pair;

      Wrong : Natural := 0;
   begin
      Section ("interning a style whose projection crosses the cap");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      for N in 1 .. 8 * Cap loop
         Collect;
         declare
            H : constant Resolved_Handle := Intern (Pair (N));
         begin
            if Value (H) /= Pair (N) then
               Wrong := Wrong + 1;
            end if;
         end;
      end loop;

      Assert (Wrong = 0,
              "every handle reads back the style it was asked for,"
              & Wrong'Image & " did not");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Interning_Across_The_Cap;

   --  A widget keeps handles across frames. An eviction under it has to
   --  leave it resolving the same style, not the style whose entry took
   --  the slot.
   procedure Test_Eviction_Under_A_Live_Widget is
      Cap : constant Positive := 64;
      W   : constant Box_Handle := Create_Handle;
      Style : constant Widget_Style :=
        From ((Background_Color => Set_Bg (RGB (33, 44, 55)),
               Padding          => Set (CSS_Box (Px (6.0))),
               Color            => Set (C (White)),
               others           => <>)).Build;
      Before : Resolved_Style;
   begin
      Section ("an eviction under a live widget");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Set_Part_Style (+W, Main_Part, Style);
      Before := Get_Resolved_Part_Style (+W, Main_Part);
      Assert (Before.Background_Color = RGB (33, 44, 55),
              "the widget resolves the style it was given");
      Assert (Is_Held (Get_Resolved_Part_Handle
                         (Widget_Handle'(+W), Main_Part)),
              "and answers with a handle the store holds");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      Fill (4 * Cap);

      Assert (Get_Resolved_Part_Style (+W, Main_Part) = Before,
              "and resolves the same style again across an eviction");
      Assert (Is_Held (Get_Resolved_Part_Handle
                         (Widget_Handle'(+W), Main_Part)),
              "into an entry the store holds now");

      --  The items a widget renders from carry handles too.
      Rebuild_All_Items (Widget_Handle'(+W));
      Assert (Item_Count (+W) > 0, "the widget carries items to style");
      Assert (Value (Get_Item (+W, 1).Computed_Style).Background_Color
                = RGB (33, 44, 55),
              "an item's computed style survives the eviction");

      Fill (4 * Cap);
      Rebuild_All_Items (Widget_Handle'(+W));
      Assert (Value (Get_Item (+W, 1).Computed_Style).Background_Color
                = RGB (33, 44, 55),
              "and again after a second one");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Eviction_Under_A_Live_Widget;

   ---------------------------------------------------------------------
   --  Regions
   ---------------------------------------------------------------------

   package VA renames Adi.CSS_Styles.Testing;
   package RT renames Adi.Resolved_Styles.Testing;
   use type VA.Arena;

   Default_Style : constant Resolved_Style := (others => <>);

   --  An arena whose number is N: arenas opened and released until the
   --  registry hands N out, which takes one round of the numbers at most.
   function Open_Number (N : VA.Arena) return VA.Arena is
      A : VA.Arena;
   begin
      for Tries in 1 .. VA.Max_Live_Arenas + 1 loop
         A := VA.Open;
         exit when A = N or else A = VA.Global;
         VA.Release (A);
      end loop;
      return A;
   end Open_Number;

   procedure Test_Region_Reads is
      Live   : constant Natural := RT.Allocated_Regions;
      Bytes  : constant Natural := RT.Allocated_Region_Bytes;
      A      : VA.Arena := VA.Open;
      Held   : constant Natural := Entry_Count;
      Gen    : constant Natural := Generation;
      H      : constant Resolved_Handle := RT.Intern_Into (A, Coloured (11, 22, 33));
      Again  : constant Resolved_Handle := RT.Intern_Into (A, Coloured (11, 22, 33));
      Other  : constant Resolved_Handle := RT.Intern_Into (A, Coloured (11, 22, 34));
      Global : constant Resolved_Handle := Intern (Coloured (11, 22, 33));
      Plain     : constant Resolved_Style := Coloured (1, 2, 3);
      Repainted : Resolved_Style := Plain;
      Relaid    : Resolved_Style := Plain;
   begin
      Section ("a region's handle reads its value");
      Assert (A /= VA.Global, "an arena is open");
      Assert (Value (H) = Coloured (11, 22, 33) and then Ref (H).Background_Color = RGB (11, 22, 33),
              "the handle reads back the value stored");
      Assert (Is_Held (H), "and is held");
      Assert (Again = H and then Other /= H, "interning in a region is canonical");
      Assert (RT.Index_Of (H) >= 2 ** 30
              and then (RT.Index_Of (H) - 2 ** 30) / 2 ** 20 = Natural (A),
              "its index is a local id of its arena");
      Assert (Global /= H and then Value (Global) = Value (H),
              "the store holds its own entry for the same value");
      Assert (Entry_Count = Held + 1 and then Generation = Gen,
              "and the region's entries are not the store's");
      Assert (RT.Region_Entries (A) = 2
              and then RT.Region_Bytes (A) > 0
              and then VA.Value_Bytes (A) = 2 * RT.Region_Entry_Bytes,
              "the region's two entries are counted, and charged to the arena:"
              & RT.Region_Entries (A)'Image & VA.Value_Bytes (A)'Image);
      Assert (RT.Intern_Into (A, Default_Style) = Default_Handle,
              "the default style takes the default handle in a region too");

      Repainted.Background_Color := RGB (4, 5, 6);
      Relaid.Padding := CSS_Box (Px (11.0));
      Assert (not Adi.Resolved_Styles.Layout_Affecting_Diff
                    (RT.Intern_Into (A, Plain), RT.Intern_Into (A, Repainted))
              and then Adi.Resolved_Styles.Layout_Affecting_Diff
                         (RT.Intern_Into (A, Plain), RT.Intern_Into (A, Relaid)),
              "a region's entries carry their layout projection");
      Assert (Layout_Of (RT.Intern_Into (A, Relaid)) /= Default_Handle
              and then Value (Layout_Of (RT.Intern_Into (A, Relaid)))
                         = Layout_Projection (Relaid),
              "which reads as the projection");

      Write (H, Coloured (9, 9, 9));
      Assert (Value (H) = Coloured (11, 22, 33), "a write through a region handle is dropped");

      VA.Release (A);
      Assert (not Is_Held (H) and then Value (H) = Default_Style
              and then Layout_Of (H) = Default_Handle,
              "released, the arena's region goes: its handle reads the default style");
      Assert (RT.Region_Entries (A) = 0, "and nothing is counted for it");
      Assert (RT.Allocated_Regions = Live and then RT.Allocated_Region_Bytes = Bytes,
              "the region and its blocks are freed");
      Assert (Is_Held (Global) and then Value (Global) = Coloured (11, 22, 33),
              "the store's entry stays");
   end Test_Region_Reads;

   --  A number comes back once every other free one has been handed out:
   --  what the old region's handles named reads the default style, never
   --  the new region's entry at the same index.
   procedure Test_Region_Reuse is
      A     : VA.Arena := VA.Open;
      First : constant VA.Arena := A;
      H     : constant Resolved_Handle := RT.Intern_Into (A, Coloured (40, 41, 42));
      Next  : Resolved_Handle;
   begin
      Section ("a region taken again under a reused number");
      VA.Release (A);
      A := Open_Number (First);
      Assert (A = First, "the number comes back");
      Next := RT.Intern_Into (A, Coloured (50, 51, 52));
      Assert (RT.Index_Of (Next) = RT.Index_Of (H) and then RT.Gen_Of (Next) /= RT.Gen_Of (H),
              "the new region's first entry has the old one's index and a new serial");
      Assert (not Is_Held (H) and then Value (H) = Default_Style,
              "the old handle reads the default style, not the new entry");
      Assert (Value (Next) = Coloured (50, 51, 52), "the new handle reads its own");
      VA.Release (A);
   end Test_Region_Reuse;

   --  A Collect clears the store alone; a region released takes nothing
   --  of the store with it.
   procedure Test_Region_And_Collect is
      Cap : constant Positive := 64;
      A   : VA.Arena := VA.Open;
      R   : constant Resolved_Handle := RT.Intern_Into (A, Coloured (60, 61, 62));
      G   : Resolved_Handle;
      Gen : Natural;
      Count : Natural;
   begin
      Section ("a Collect and a region");
      if not RT.Cap_Lowers then
         Skip_Eviction;
      else
         Gen := Generation;
         RT.Set_Entry_Cap (Cap);
         Fill (4 * Cap);
         Assert (Generation > Gen, "the store clears at its cap");
         Assert (Is_Held (R) and then Value (R) = Coloured (60, 61, 62),
                 "a region's entry stands across the clear");
         RT.Set_Entry_Cap (RT.Default_Entry_Cap);
      end if;
      G := Intern (Coloured (63, 64, 65));
      Count := Entry_Count;
      for K in 1 .. 300 loop
         G := RT.Intern_Into (A, Ordered (K));
      end loop;
      G := Intern (Coloured (63, 64, 65));
      Assert (Entry_Count = Count, "a region's entries leave the store's count alone");
      VA.Release (A);
      Assert (Is_Held (G) and then Value (G) = Coloured (63, 64, 65) and then Entry_Count = Count,
              "and its release leaves the store's entries as they were");
   end Test_Region_And_Collect;

   --  Each entry is charged to the arena's budget; past it a new style
   --  is refused, takes the default handle and is counted, and what the
   --  region holds stands.
   procedure Test_Region_Budget is
      Regions  : constant Natural := RT.All_Region_Entries;
      Live     : constant Natural := RT.Allocated_Regions;
      Bytes    : constant Natural := RT.Allocated_Region_Bytes;
      A        : VA.Arena := VA.Open;
      Cost     : constant Natural := RT.Region_Entry_Bytes;
      First    : constant Resolved_Handle := RT.Intern_Into (A, Ordered (1));
      Held     : constant Natural := Entry_Count;
      K        : Natural := 1;
      Last     : Resolved_Handle;
      Refused  : Natural;

      --  A colour and an order: the projection, the order alone, is a
      --  second entry.
      function Pair (N : Natural) return Resolved_Style is
         Result : Resolved_Style := (others => <>);
      begin
         Result.Background_Color := RGB (N mod 256, 3, 4);
         Result.Order := Order_Value (N);
         return Result;
      end Pair;
   begin
      Section ("a region's budget");
      --  An order alone is its own projection: one entry each.
      while VA.Max_Arena_Bytes - VA.Value_Bytes (A) >= 2 * Cost loop
         K := K + 1;
         Last := RT.Intern_Into (A, Ordered (K));
      end loop;
      Assert (Is_Held (Last) and then VA.Refused (A) = 0,
              "the region takes entries up to the budget:" & K'Image);
      Assert (VA.Value_Bytes (A) = RT.Region_Entries (A) * Cost,
              "each charged" & Cost'Image & " bytes");

      --  Room for one entry more: the style is taken; its projection,
      --  asked for once the room is gone, is refused, and the entry
      --  stands for its own layout.
      Last := RT.Intern_Into (A, Pair (K + 1));
      Assert (Is_Held (Last) and then VA.Refused (A) = 0,
              "a style is taken in the last room, its projection not asked for");
      Assert (Layout_Of (Last) = Last and then VA.Refused (A) = 1,
              "asked for, the projection is refused: the entry is its own layout "
              & "handle, so a comparison through it reports a change");
      Assert (Layout_Of (Last) = Last and then VA.Refused (A) = 1,
              "and stays so, refused once");

      Refused := VA.Refused (A);
      Last := RT.Intern_Into (A, Ordered (K + 2));
      Assert (Last = Default_Handle and then VA.Refused (A) = Refused + 1,
              "past the budget a new style takes the default handle, counted");
      Assert (RT.Intern_Into (A, Ordered (2)) /= Default_Handle
              and then Value (RT.Intern_Into (A, Ordered (2))) = Ordered (2),
              "one held is still found");
      Assert (Is_Held (First) and then VA.Value_Bytes (A) <= VA.Max_Arena_Bytes,
              "what the region holds stands, within the budget");
      Assert (Entry_Count = Held, "and the store takes none of it");
      VA.Release (A);
      Assert (RT.All_Region_Entries = Regions,
              "released, its region's entries are counted no more");
      Assert (RT.Allocated_Regions = Live and then RT.Allocated_Region_Bytes = Bytes,
              "and the full region and its blocks are freed");
   end Test_Region_Budget;

   --  A region projects an entry the first time Layout_Of asks, into
   --  the region and charged once; never asked, it holds none.
   procedure Test_Region_Lazy_Projection is
      A       : VA.Arena := VA.Open;
      Cost    : constant Natural := RT.Region_Entry_Bytes;
      Relaid  : Resolved_Style := Coloured (5, 6, 7);
      H, L1, L2, Ignored : Resolved_Handle;
      Before  : Natural;
   begin
      Section ("a region's layout projections are made when asked for");
      Relaid.Padding := CSS_Box (Px (13.0));
      H := RT.Intern_Into (A, Relaid);
      for K in 1 .. 20 loop
         Ignored := RT.Intern_Into
           (A, (Ordered (K) with delta Background_Color => RGB (K, 9, 9)));
      end loop;
      Assert (RT.Region_Entries (A) = 21 and then VA.Value_Bytes (A) = 21 * Cost,
              "twenty-one styles, none asked for, hold twenty-one entries:"
              & RT.Region_Entries (A)'Image);
      Before := RT.Region_Entries (A);
      L1 := Layout_Of (H);
      Assert (RT.Region_Entries (A) = Before + 1
              and then VA.Value_Bytes (A) = (Before + 1) * Cost,
              "the first Layout_Of adds the projection, charged once");
      L2 := Layout_Of (H);
      Assert (L2 = L1 and then RT.Region_Entries (A) = Before + 1,
              "a second answers the same handle and adds nothing");
      Assert (Value (L1) = Layout_Projection (Relaid)
              and then Value (L1) = Value (Layout_Of (Intern (Relaid))),
              "it is the projection the store makes of the same style");
      Assert (RT.Index_Of (L1) >= 2 ** 30 and then Layout_Of (L1) = L1,
              "in the region, and its own projection");
      VA.Release (A);
   end Test_Region_Lazy_Projection;

   --  A region's blocks double from four entries to the store's 128:
   --  a few styles hold a few cells, and no entry moves as it grows.
   procedure Test_Region_Blocks is
      Live   : constant Natural := RT.Allocated_Regions;
      Bytes  : constant Natural := RT.Allocated_Region_Bytes;
      A      : VA.Arena := VA.Open;
      Size   : constant Natural := Resolved_Style'Max_Size_In_Storage_Elements;
      H      : array (1 .. 300) of Resolved_Handle;
      First  : Const_Style_Access;
      Wrong  : Natural := 0;
   begin
      Section ("a region's blocks grow with it");
      H (1) := RT.Intern_Into (A, Coloured (1, 200, 1));
      First := Ref (H (1));
      Assert (RT.Region_Bytes (A) = 4 * Size, "one style holds a block of four:"
              & RT.Region_Bytes (A)'Image);
      for K in 2 .. 10 loop
         H (K) := RT.Intern_Into (A, Coloured (K, 200, 1));
      end loop;
      Assert (RT.Region_Bytes (A) = 12 * Size, "ten hold blocks of four and eight");
      for K in 11 .. 300 loop
         H (K) := RT.Intern_Into (A, Coloured (K mod 256, 200, K / 256 + 1));
      end loop;
      Assert (RT.Region_Entries (A) = 300
              and then RT.Region_Bytes (A) = (4 + 8 + 16 + 32 + 64 + 128 + 128) * Size,
              "three hundred hold the small blocks and two of 128:"
              & RT.Region_Bytes (A)'Image);
      for K in H'Range loop
         if Value (H (K)) /= Coloured (K mod 256, 200, (if K <= 10 then 1 else K / 256 + 1)) then
            Wrong := Wrong + 1;
         end if;
      end loop;
      Assert (Wrong = 0, "every entry reads its own value across the block edges:" & Wrong'Image);
      Assert (Ref (H (1)) = First, "and the first entry's address has not moved");
      Assert (RT.Allocated_Regions = Live + 1
              and then RT.Allocated_Region_Bytes = Bytes + RT.Region_Bytes (A),
              "the blocks allocated are the ones counted");
      VA.Release (A);
      Assert (RT.Allocated_Regions = Live and then RT.Allocated_Region_Bytes = Bytes,
              "released, every block is freed");
   end Test_Region_Blocks;

   --  The handle layout at its ends: arenas 1 and 1,023, the first index,
   --  and the largest a handle can carry.
   procedure Test_Region_Encoding is
      One  : VA.Arena := Open_Number (1);
      Last : VA.Arena := Open_Number (1_023);
      H1, H2 : Resolved_Handle;
   begin
      Section ("region handles at the ends of the layout");
      Assert (One = 1 and then Last = 1_023, "arenas 1 and 1,023 open");
      H1 := RT.Intern_Into (One, Coloured (70, 71, 72));
      H2 := RT.Intern_Into (Last, Coloured (73, 74, 75));
      Assert (RT.Index_Of (H1) = 2 ** 30 + 2 ** 20 + 1
              and then RT.Index_Of (H2) = 2 ** 30 + 1_023 * 2 ** 20 + 1,
              "the first entries' indexes:" & RT.Index_Of (H1)'Image & RT.Index_Of (H2)'Image);
      Assert (Value (H1) = Coloured (70, 71, 72) and then Value (H2) = Coloured (73, 74, 75),
              "each reads its own value");
      declare
         Largest : constant Resolved_Handle := RT.Handle (Natural'Last, RT.Gen_Of (H2));
         Zeroth  : constant Resolved_Handle := RT.Handle (2 ** 30 + 1_023 * 2 ** 20, RT.Gen_Of (H2));
         No_Arena : constant Resolved_Handle := RT.Handle (2 ** 30 + 5, RT.Gen_Of (H2));
      begin
         Assert (Natural'Last = 2 ** 30 + 1_023 * 2 ** 20 + (2 ** 20 - 1),
                 "the largest index is arena 1,023's last");
         Assert (not Is_Held (Largest) and then Value (Largest) = Default_Style
                 and then Layout_Of (Largest) = Default_Handle,
                 "an index past what the region holds reads the default style");
         Assert (not Is_Held (Zeroth) and then Value (Zeroth) = Default_Style,
                 "so does index 0 of a region");
         Assert (not Is_Held (No_Arena) and then Value (No_Arena) = Default_Style,
                 "and a local id of no arena");
         Write (Largest, Coloured (1, 1, 1));
         Assert (Value (H2) = Coloured (73, 74, 75), "a write through one reaches nothing");
      end;
      VA.Release (One);
      VA.Release (Last);
   end Test_Region_Encoding;

   ---------------------------------------------------------------------
   --  Animation scratch
   ---------------------------------------------------------------------

   procedure Test_Scratch_Pool is
      Slots : array (1 .. Scratch_Slots) of Scratch_Slot;
      Over  : Scratch_Slot;
      Held  : constant Natural := Entry_Count;
      One   : Resolved_Handle;
   begin
      Section ("the animation scratch pool");

      Assert (Held_Scratch = 0, "the pool starts empty");

      for I in Slots'Range loop
         Slots (I) := Acquire_Scratch;
         Assert (Slots (I) /= No_Scratch,
                 "slot" & I'Image & " is there to take");
      end loop;

      Over := Acquire_Scratch;
      Assert (Over = No_Scratch,
              "a start that finds the pool full is refused a slot");
      Assert (Held_Scratch = Scratch_Slots, "every slot is taken");

      One := Current_Cell (Slots (1));
      Write (One, Coloured (7, 7, 7));
      Assert (Value (One).Background_Color = RGB (7, 7, 7),
              "a scratch cell reads back what was written to it");
      Assert (From_Cell (Slots (1)) /= Current_Cell (Slots (1)),
              "the two cells of a slot are distinct");
      Assert (Entry_Count = Held,
              "and an interpolated style never enters the store");

      for I in Slots'Range loop
         Release_Scratch (Slots (I));
      end loop;
      Assert (Held_Scratch = 0, "released slots go back to the pool");
      Assert (not Is_Held (One),
              "and a handle into a released slot stops being answerable");
      Assert (Value (One) = Resolved_Style'(others => <>),
              "reading it gives the default style rather than the next "
              & "animation's");

      declare
         Reused : Scratch_Slot := Acquire_Scratch;
      begin
         Assert (Reused /= No_Scratch, "the pool hands the slot out again");
         Write (One, Coloured (9, 9, 9));
         Assert (Value (Current_Cell (Reused))
                   /= Coloured (9, 9, 9),
                 "a write through the stale handle does not reach it");
         Release_Scratch (Reused);
      end;
   end Test_Scratch_Pool;

   --  An item caches its style by handle, and Apply_Styles_To_Items is
   --  the only thing that puts a live one back. Update reaches that
   --  through Is_Dirty alone, so a widget that has gone clean is asked
   --  nothing until something dirties it again -- while rendering reads
   --  the handle with no resolution behind it. Rebuild_All_Items would
   --  re-apply unconditionally and step over the gate under test, so it
   --  has no place here.
   procedure Test_Eviction_Under_A_Clean_Widget is
      Cap   : constant Positive := 64;
      W     : constant Box_Handle := Create_Handle;
      Style : constant Widget_Style :=
        From ((Background_Color => Set_Bg (RGB (61, 72, 83)),
               Padding          => Set (CSS_Box (Px (4.0))),
               others           => <>)).Build;
      Gen   : Natural;
   begin
      Section ("an eviction under a widget that has gone clean");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Set_Part_Style (+W, Main_Part, Style);
      Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 120.0, Height => 40.0));
      Update (Widget_Handle'(+W));

      Assert (Item_Count (+W) > 0, "the widget carries items to draw");
      Assert (Value (Get_Item (+W, 1).Computed_Style).Background_Color
                = RGB (61, 72, 83),
              "and an item carries the widget's own style");
      Assert (not Is_Dirty (Widget_Handle'(+W)),
              "the widget is clean, so Update will not revisit it");

      Gen := Generation;
      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      Fill (4 * Cap);
      Assert (Generation > Gen, "churn elsewhere cleared the store");
      Assert (not Is_Dirty (Widget_Handle'(+W)),
              "and dirtied nothing, so nothing has asked this widget "
              & "for a style since");

      --  The ordinary frame that follows: Update, then the draw reads
      --  what Update left in the items.
      Update (Widget_Handle'(+W));
      Assert (Value (Get_Item (+W, 1).Computed_Style).Background_Color
                = RGB (61, 72, 83),
              "the item draws the widget's own style rather than the "
              & "default the store answers a stale handle with");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Eviction_Under_A_Clean_Widget;

   --  The same for a child: Update descends only into a dirty child, so
   --  a clean leaf under a dirty parent is reached only by a walk that
   --  does not consult Is_Dirty on the way down.
   procedure Test_Eviction_Under_A_Clean_Child is
      Cap    : constant Positive := 64;
      Parent : constant Box_Handle := Create_Handle;
      Child  : constant Box_Handle := Create_Handle;
      Style  : constant Widget_Style :=
        From ((Background_Color => Set_Bg (RGB (91, 102, 113)),
               others           => <>)).Build;
   begin
      Section ("an eviction under a clean child of a dirty parent");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Add_Child (Widget_Handle'(+Parent), Widget_Handle'(+Child));
      Set_Part_Style (+Child, Main_Part, Style);
      Set_Geometry (+Parent,
                    (X => 0.0, Y => 0.0, Width => 200.0, Height => 80.0));
      Set_Geometry (+Child,
                    (X => 0.0, Y => 0.0, Width => 100.0, Height => 40.0));
      Update (Widget_Handle'(+Parent));

      Assert (Item_Count (+Child) > 0, "the child carries items to draw");
      Assert (not Is_Dirty (Widget_Handle'(+Child)),
              "and is clean after the update");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      Fill (4 * Cap);

      --  Only the parent is dirtied, which is what an ordinary frame
      --  looks like when one widget changed and the rest did not.
      Mark_Render_Dirty (Widget_Handle'(+Parent));
      Update (Widget_Handle'(+Parent));

      Assert (Value (Get_Item (+Child, 1).Computed_Style).Background_Color
                = RGB (91, 102, 113),
              "the child's item draws the child's own style");

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Eviction_Under_A_Clean_Child;

   --  An Html_View lays its document out once and keeps the result,
   --  items and all. Those items hold their styles by handle, in the
   --  document's region, which a clear of the store leaves alone; the
   --  view's own main and text styles, which the key that decides
   --  whether the layout still stands holds, are the store's. Update
   --  dirties the subtree and Build_Items runs: the key, through the
   --  store's generation and those two handles, sees the clear and the
   --  layout is rebuilt, and what it hands on reads the document's
   --  styles before the frame and after it.
   procedure Test_Eviction_Under_A_Cached_Html_Layout is
      Cap : constant Positive := 64;
      V   : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Idx : Natural := 0;
      Gen : Natural;

      function First_Text return Natural is
      begin
         for I in 1 .. Item_Count (+V) loop
            if Get_Item (+V, I).Kind = Adi.Widget.Text_Item then
               return I;
            end if;
         end loop;
         return 0;
      end First_Text;

      function Text_Colour return Color_Value is
        (Value (Get_Item (+V, Positive (Idx)).Computed_Style).Color);
   begin
      Section ("an eviction under a cached html layout");
      if not Adi.Resolved_Styles.Testing.Cap_Lowers then
         Skip_Eviction;
         return;
      end if;

      Set_Geometry (+V, (X => 0.0, Y => 0.0, Width => 400.0, Height => 200.0));
      Adi.Widget.Html_View.Set_HTML
        (V, "<p style='color: rgb(61, 72, 83);'>paragraph</p>");
      Update (Widget_Handle'(+V));

      Idx := First_Text;
      Assert (Idx > 0, "the document lays out to a text item");
      if Idx > 0 then
         Assert (Text_Colour = RGB (61, 72, 83),
                 "carrying the colour the document gave it");
      end if;

      Gen := Generation;
      Adi.Resolved_Styles.Testing.Set_Entry_Cap (Cap);
      Fill (4 * Cap);
      Assert (Generation > Gen, "churn elsewhere cleared the store");
      if Idx > 0 then
         Assert (Text_Colour = RGB (61, 72, 83),
                 "the item still reads the document's colour: the clear left its region");
      end if;

      --  The ordinary frame that follows.
      Update (Widget_Handle'(+V));

      Idx := First_Text;
      Assert (Idx > 0, "the item is still there after that frame");
      if Idx > 0 then
         Assert (Text_Colour = RGB (61, 72, 83),
                 "and still draws the document's colour rather than the "
                 & "default the store answers a stale handle with");
      end if;

      Adi.Resolved_Styles.Testing.Set_Entry_Cap
        (Adi.Resolved_Styles.Testing.Default_Entry_Cap);
   end Test_Eviction_Under_A_Cached_Html_Layout;

   ---------------------------------------------------------------------
   --  A transition against the pool
   ---------------------------------------------------------------------

   --  Two states apart in one property, with a transition long enough
   --  that it is still running when the test looks.
   function Animated_Style return Widget_Style is
     (From ((Background_Color => Set_Bg (RGB (10, 10, 10)),
             Transition       =>
               Set (Transition_Spec'(Duration   => 10.0,
                                     Easing     => Linear,
                                     Properties => All_Properties)),
             others           => <>))
        .On (When_State (State_Hovered),
             (Background_Color => Set_Bg (RGB (200, 10, 10)),
              others           => <>))
        .Build);

   --  Drives a widget from its resting style into its hovered one.
   procedure Hover (W : Box_Handle) is
   begin
      Set_Part_Style (+W, Main_Part, Animated_Style);
      Rebuild_All_Items (Widget_Handle'(+W));
      Set_Hovered (+W, True);
      Rebuild_All_Items (Widget_Handle'(+W));
   end Hover;

   procedure Test_A_Transition_Takes_A_Slot is
      Before : constant Natural := Held_Scratch;
      W      : constant Box_Handle := Create_Handle;
      Mid    : Resolved_Style;
   begin
      Section ("a running transition holds one scratch slot");

      Hover (W);
      Assert (Held_Scratch = Before + 1,
              "starting a transition takes a slot");

      Mid := Value (Get_Item (+W, 1).Computed_Style);
      Assert (Mid.Background_Color /= RGB (10, 10, 10)
                and then Mid.Background_Color /= RGB (200, 10, 10),
              "and the item renders a style between the two ends");

      declare
         H : Widget_Handle := +W;
      begin
         Destroy (H);
      end;
      Assert (Held_Scratch = Before,
              "destroying the widget gives the slot back");
   end Test_A_Transition_Takes_A_Slot;

   --  Past the pool a transition cannot start, and the part takes its
   --  target outright -- the path a zero duration already takes.
   procedure Test_A_Full_Pool_Snaps is
      Widgets : array (1 .. Scratch_Slots + 4) of Box_Handle;
      Snapped : Natural := 0;
   begin
      Section ("a start that finds the pool full");

      for I in Widgets'Range loop
         Widgets (I) := Create_Handle;
         Hover (Widgets (I));
      end loop;

      Assert (Held_Scratch = Scratch_Slots, "every slot is taken");

      for I in Widgets'Range loop
         if Value (Get_Item (+Widgets (I), 1).Computed_Style).Background_Color
              = RGB (200, 10, 10)
         then
            Snapped := Snapped + 1;
         end if;
      end loop;
      Assert (Snapped = Widgets'Length - Scratch_Slots,
              "the widgets past the pool show the target outright");

      for I in Widgets'Range loop
         declare
            H : Widget_Handle := +Widgets (I);
         begin
            Destroy (H);
         end;
      end loop;
      Assert (Held_Scratch = 0, "and every slot comes back");
   end Test_A_Full_Pool_Snaps;

   ---------------------------------------------------------------------
   --  Size chain
   ---------------------------------------------------------------------

   procedure Test_Sizes is
      procedure Row (Name : String; Bytes : Natural) is
         Pad : constant String := [1 .. 28 - Name'Length => ' '];
      begin
         Put_Line ("      " & Name & Pad & Natural'Image (Bytes));
      end Row;
   begin
      Section ("size chain, bytes: 'Max_Size_In_Storage_Elements");

      Row ("Resolved_Style",
           Resolved_Style'Max_Size_In_Storage_Elements);
      Row ("Resolved_Handle",
           Resolved_Handle'Max_Size_In_Storage_Elements);
      Row ("Scratch_Slot", Scratch_Slot'Max_Size_In_Storage_Elements);
      Row ("Part_Transition", Adi.Widget.Testing.Part_Transition_Bytes);
      Row ("Cached_Resolved", Adi.Widget.Testing.Cached_Resolved_Bytes);
      Row ("Transitions", Adi.Widget.Testing.Transitions_Bytes);
      Row ("Item", Adi.Widget.Testing.Item_Bytes);
      Row ("Widget", Adi.Widget.Testing.Widget_Bytes);
      Row ("Widget + 2.72 items",
           Adi.Widget.Testing.Widget_Bytes
           + (272 * Adi.Widget.Testing.Item_Bytes) / 100);
      Row ("store, entries", Entry_Count);
      Row ("store, bytes", Entry_Bytes);

      --  Nothing here may put finalization back on the chain: a
      --  controlled component would make every style-typed object
      --  controlled again.
      Assert (Resolved_Handle'Finalization_Size = 0,
              "a handle is flat");
      Assert (Resolved_Style'Finalization_Size = 0,
              "and so is the value it names");

      --  Fourteen parts and a pair of handles per part, against the
      --  fourteen records each of these arrays carried by value.
      Assert (Adi.Widget.Testing.Cached_Resolved_Bytes <= 128,
              "the per-part resolved cache is fourteen handles");
      Assert (Adi.Widget.Testing.Transitions_Bytes <= 560,
              "and a widget's transitions carry handles too");
      Assert (Adi.Widget.Testing.Item_Bytes
                < Resolved_Style'Max_Size_In_Storage_Elements,
              "an item is smaller than one resolved style");
      Assert (Adi.Widget.Testing.Widget_Bytes <= 4096,
              "a widget is under four kilobytes");
   end Test_Sizes;

begin
   Start_Suite ("Resolved Store Test");

   --  First, while every arena number is free.
   Test_Region_Encoding;
   Test_Interning_Is_Canonical;
   Test_Default_Handle;
   Test_Layout_Handle;
   Test_Scratch_Pool;
   Test_Eviction_Invalidates_Old_Handles;
   Test_Interning_Across_The_Cap;
   Test_Eviction_Under_A_Live_Widget;
   Test_Eviction_Under_A_Clean_Widget;
   Test_Eviction_Under_A_Clean_Child;
   Test_Eviction_Under_A_Cached_Html_Layout;
   Test_A_Transition_Takes_A_Slot;
   Test_A_Full_Pool_Snaps;
   Test_Region_Reads;
   Test_Region_Reuse;
   Test_Region_And_Collect;
   Test_Region_Budget;
   Test_Region_Lazy_Projection;
   Test_Region_Blocks;
   Test_Sizes;

   Finish;
end Resolved_Store_Test;
