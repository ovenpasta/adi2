--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles; use Adi.CSS_Styles;
private with Adi.Slot_Pool;
private with Adi.Value_Arenas;

--  The resolved styles the runtime holds: one store for the
--  application's and its widgets', and a region of its own for each
--  document an HTML view holds, freed with the document. Interning is
--  canonical within each, so equal values share a handle there and a
--  handle comparison is a value comparison. A widget, an item and a
--  transition each name a value by handle rather than carrying one.
package Adi.Resolved_Styles is

   type Resolved_Handle is private;

   --  What a style with nothing set resolves to. Every holder starts here.
   Default_Handle : constant Resolved_Handle;

   --  Into the store; while an HTML view reads or lays out a document,
   --  into that document's region, which its budget bounds: a style the
   --  budget refuses takes the default handle. An application, outside
   --  any view's work (its callbacks included), interns into the store.
   --  A style read from a document's item names that document's values
   --  and is not for the application to intern: a development build
   --  raises Program_Error.
   function Intern (S : Resolved_Style) return Resolved_Handle;

   --  The stored value. A handle the store no longer holds -- one taken
   --  before an eviction, one into a released scratch slot, or one into
   --  the region of a document dropped since -- reads as the default
   --  style, which Is_Held distinguishes.
   function Value (H : Resolved_Handle) return Resolved_Style;

   type Const_Style_Access is access constant Resolved_Style;

   --  The stored value in place, for a reader that would otherwise copy
   --  the whole record to reach one component. Which event ends it
   --  follows the handle. A store handle: the address stays good for the
   --  life of the process, and the value under it stands until the next
   --  Collect. A handle into a scratch slot: the address stays good for
   --  the life of the process, and the value stands until that slot is
   --  released or handed out again, which Collect never does and
   --  Acquire_Scratch and Release_Scratch both do -- reached from
   --  Adi.Animation's Start, Cancel and Advance, and from
   --  Destroy_Subtree. A handle into a document's region: the address
   --  and the value stand until the document is dropped (Set_HTML,
   --  Clear, a failure, the view's end); a Collect leaves them. Never
   --  hold the result past the statement that dereferences it, and never
   --  across a call that may reach any of these.
   function Ref (H : Resolved_Handle) return not null Const_Style_Access;

   function Is_Held (H : Resolved_Handle) return Boolean;

   ---------------------------------------------------------------------------
   --  Layout inputs
   ---------------------------------------------------------------------------

   --  The layout-affecting properties of a stored value, projected onto
   --  the defaults and interned on their own. Equal layout handles are
   --  equal layout inputs, exactly.
   function Layout_Of (H : Resolved_Handle) return Resolved_Handle;

   function Layout_Affecting_Diff (A, B : Resolved_Handle) return Boolean is
     (Layout_Of (A) /= Layout_Of (B));

   --  The projection itself, for a test that pins it against
   --  Adi.CSS_Styles.Layout_Affecting_Diff.
   function Layout_Projection (S : Resolved_Style) return Resolved_Style;

   ---------------------------------------------------------------------------
   --  Lifetime
   ---------------------------------------------------------------------------

   --  Clears the store when it has passed its cap, and raises
   --  Generation; documents' regions are left as they are. This is the
   --  one place a store handle stops naming its value, so a caller that
   --  drives it once per frame -- Adi.Widget.Update does -- gives every
   --  handle minted in a frame the whole of that frame. Interning never
   --  clears on its own: a clear taken inside it would strand the
   --  handles the frame had already handed out.
   procedure Collect;

   --  Rises at a Collect that cleared. A holder that keeps a handle
   --  across frames keeps this beside it and resolves again on a
   --  difference.
   function Generation return Natural;

   --  Entries the store holds, and the storage elements the blocks
   --  behind them occupy; documents' regions are not counted. A clear
   --  takes the count to zero and keeps the blocks for the entries that
   --  follow. The count passes the cap by what one frame interns past
   --  it, since Collect is what acts on it.
   function Entry_Count return Natural;
   function Entry_Bytes return Natural;

   --  Entries past which the next Collect clears the store. The count is
   --  read against this, as texture residency is read against the
   --  texture budget.
   function Entry_Cap return Natural;

   ---------------------------------------------------------------------------
   --  Animation scratch
   ---------------------------------------------------------------------------

   --  A transition mints an interpolated style every frame. Those live
   --  in a fixed pool rather than in the store, which holds only values
   --  the cascade produced. A slot carries two cells: where the
   --  transition starts from, and where it stands this frame.
   Scratch_Slots : constant := 64;

   type Scratch_Slot is private;
   No_Scratch : constant Scratch_Slot;

   --  No_Scratch when every slot is taken; the caller then assigns the
   --  target directly, as a part with a zero duration does.
   function Acquire_Scratch return Scratch_Slot;
   procedure Release_Scratch (S : in out Scratch_Slot);
   function Held_Scratch return Natural;

   function From_Cell (S : Scratch_Slot) return Resolved_Handle;
   function Current_Cell (S : Scratch_Slot) return Resolved_Handle;

   --  Writes through a scratch handle. A store handle is canonical, so a
   --  write through one is dropped.
   procedure Write (H : Resolved_Handle; S : Resolved_Style);

private

   type Resolved_Handle is record
      Index : Natural := 0;
      Gen   : Natural := 0;
   end record;

   Default_Handle : constant Resolved_Handle := (Index => 0, Gen => 0);

   type Scratch_Cells is array (1 .. 2) of aliased Resolved_Style;

   --  Never `use Scratch_Pool`. The body's Held is the store's entry
   --  count and the pool's Held is its occupancy; a use clause hides one
   --  behind the other under RM 8.3, and -gnatwa says nothing. Reach the
   --  pool through Scratch_Pool.<name>, or through the operations
   --  Scratch_Slot inherits below.
   --
   --  Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations) is
   --  accepted on an instantiation and rejected here, charged against
   --  Scratch_Cells' default-initialization procedure at Slot_Entry.Item
   --  rather than against any pool code: a payload whose components
   --  carry no defaults passes both, and tests/src/slot_pool_test.adb
   --  instantiates under both.
   package Scratch_Pool is new Adi.Slot_Pool
     (Payload => Scratch_Cells, Capacity => Scratch_Slots);

   --  The pool's own slot serial is what a handle into a slot carries
   --  in Resolved_Handle.Gen, where a handle into the store carries the
   --  store's generation there.
   type Scratch_Slot is new Scratch_Pool.Slot;

   No_Scratch : constant Scratch_Slot := Scratch_Slot (Scratch_Pool.No_Slot);

   ---------------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------------

   --  Entries past which Collect clears the store (Entry_Cap): every
   --  handle into it then reads as the default style, and its holders
   --  resolve again.
   Cap_Entries : constant := 16_384;

   --  A cap Collect reads in Cap_Entries' place, for a test to reach the
   --  clear without interning its way there (Adi.Resolved_Styles.Testing);
   --  honoured in development builds alone. Zero puts Cap_Entries back.
   procedure Lower_Cap (Entries : Natural);

   ---------------------------------------------------------------------------
   --  Regions
   ---------------------------------------------------------------------------

   --  S interned into Arena's region, the set of resolved styles that
   --  goes with a value arena (Adi.Value_Arenas): made the first time,
   --  hash-consed as the store is, each entry charged to the arena's
   --  budget, an entry's layout projection made when Layout_Of first
   --  asks for it, freed as the arena is released. The default handle for an
   --  arena not open, and for an entry the budget refuses; the store's
   --  Intern for Global_Values.
   function Intern_In
     (Arena : Adi.Value_Arenas.Value_Arena; S : Resolved_Style) return Resolved_Handle;

   --  What the arena's budget is charged for a region's entry: the value
   --  and what holding it takes besides (its index slot, its digest
   --  bucket, allocator headers). The blocks the entries sit in come on
   --  top: at most the last one allocated unfilled.
   Region_Entry_Bytes : constant Natural :=
     Resolved_Style'Max_Size_In_Storage_Elements + Adi.Value_Arenas.Entry_Overhead;

   --  The regions allocated and not yet freed, and the cells their blocks
   --  hold, as the allocations and frees themselves count them: for a
   --  test that a region released is freed (Adi.Resolved_Styles.Testing).
   function Allocated_Regions return Natural;
   function Allocated_Region_Cells return Natural;

end Adi.Resolved_Styles;
