--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Finalization;

private with Ada.Unchecked_Conversion;
private with Interfaces;

--  Value arenas: a set of the style value stores freed whole, which
--  Adi.Widget.Html_View opens for a document. Private to the library:
--  Adi.CSS_Styles and Adi.CSS_Calc keep an arena's stores, the view
--  owns the arenas, and Adi.Value_Arenas.Writers names the writers that
--  take an arena.
--
--  A value in an arena is named by a local id, so a reader is told
--  nothing: Local_Bit, the arena's number in the ten bits above
--  Arena_Unit, the index in the twenty below. A stored
--  Adi.CSS_Styles.Value_Ref carries one under its stored bit; a
--  CSS_Text_Id, Paint_Id, Dash_Array_Id, Grid_Lines_Id or Grid_Tracks_Id
--  is one. A global index stays below Local_Bit. Once an arena is
--  released, what named a value in it reads as its type's none until
--  its number is taken again, which happens once every other free
--  number has been handed out since: then a reference kept from the
--  released arena reads the new arena's value at its index (within the
--  new arena's store: wrong, never out of bounds).
--
--  A writer interns where the write scope says (Target), or where an
--  Into of Writers says, for the capped kinds: gradients, paints, dash
--  arrays, grid lines and their sets, calc() expressions. The other
--  kinds stay global (Uncapped_Local). A value naming an arena's value
--  goes to that arena whatever it was told, so the global stores never
--  hold one.
private package Adi.Value_Arenas is

   ---------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------

   --  Arenas open at once. Past it Open answers Global_Values, and the
   --  caller interns into the global stores.
   Max_Live_Arenas : constant := 1_023;

   --  Values of one type an arena holds, the index a local id carries.
   --  Past it a new value is refused and reads as its type's none.
   Max_Arena_Values : constant := 2 ** 20 - 1;

   --  The heap an arena's entries take: each charged its value's bytes
   --  (a text's characters twice, a list's lengths, an expression's
   --  nodes and key) and Entry_Overhead. Past it a new value is refused
   --  as above. The value vectors' spare capacity comes on top: at most
   --  the values' own bytes again.
   Max_Arena_Bytes : constant := 16 * 2 ** 20;

   --  What an entry takes on the heap besides its value: its index slot,
   --  its digest bucket's node and vector, allocator headers. Measured:
   --  152 to 170 bytes of heap for each 50,000 small entries (colours,
   --  sizes, short texts), 612 for a 456-byte gradient.
   Entry_Overhead : constant := 150;

   --  The byte budget is reached first: Max_Arena_Values entries take at
   --  least that many times Entry_Overhead. A calc() table's index counts
   --  nodes, charged their own size and an Entry_Overhead an expression,
   --  which Adi.CSS_Calc holds to the same bound. Max_Arena_Values is
   --  then the guard the index field needs, never the limit a document
   --  meets.
   pragma Compile_Time_Error
     (Max_Arena_Values * Entry_Overhead <= Max_Arena_Bytes,
      "an arena could fill its index before its budget");

   ---------------------------------------------------------------------
   --  Arenas and the write scope
   ---------------------------------------------------------------------

   --  An arena by number; 0 the global stores; Scope_Values whatever the
   --  write scope names.
   type Value_Arena is range -1 .. Max_Live_Arenas;
   subtype Arena_Number is Value_Arena range 1 .. Max_Live_Arenas;

   Global_Values : constant Value_Arena := 0;
   Scope_Values  : constant Value_Arena := -1;

   --  The arena the write scope names; never Scope_Values. A scope spans
   --  the writer's own work, never an application callback.
   Target : Value_Arena := Global_Values;

   function Destination (Into : Value_Arena) return Value_Arena is
     (if Into = Scope_Values then Target else Into);

   --  Enter makes Arena the scope's (Scope_Values leaves it as it is),
   --  Saved what it was; Leave (Saved) puts that back.
   procedure Enter (Arena : Value_Arena; Saved : out Value_Arena);
   procedure Leave (Saved : Value_Arena);

   --  Enter (Arena) for the object's life, left as it goes: on a return
   --  and on an exception too.
   type Write_Scope (Arena : Value_Arena) is
     new Ada.Finalization.Limited_Controlled with private;

   --  Whether a scope, or a writer's Into, takes the kinds without a cap
   --  of their own (the other value stores, text) into its arena. False:
   --  they stay global, and an arena holds the capped kinds and what
   --  names them. Read only where a writer names an arena. Set by tests
   --  alone (Adi.CSS_Styles.Testing), to reach every store's local path.
   --  The stage-2 switch: when the uncapped stores go local it becomes
   --  True and goes, with value_store_growth_test's Value_Stores_Shared.
   Uncapped_Local : Boolean := False;

   ---------------------------------------------------------------------
   --  Local ids
   ---------------------------------------------------------------------

   Local_Bit  : constant := 2 ** 30;
   Arena_Unit : constant := 2 ** 20;

   function Local_Id (A : Arena_Number; Index : Natural) return Natural is
     (Local_Bit + Natural (A) * Arena_Unit + Index)
   with Pre => Index < Arena_Unit;

   function Is_Local_Id (Id : Natural) return Boolean is (Id >= Local_Bit);

   function Arena_Of_Id (Id : Natural) return Value_Arena is
     (if Id >= Local_Bit then Value_Arena ((Id - Local_Bit) / Arena_Unit)
      else Global_Values);

   function Local_Index (Id : Natural) return Natural is (Id mod Arena_Unit);

   --  The id naming entry Index of A: Index itself for Global_Values.
   function Id (A : Value_Arena; Index : Natural) return Natural is
     (if A in Arena_Number then Local_Id (A, Index) else Index)
   with Pre => Index < Arena_Unit;

   --  A calc() expression in an arena's table is named by a length whose
   --  amount is the negative Float whose bits are those of -1.0 plus the
   --  local id less Local_Bit: a Float holds no 30-bit number, so the
   --  bits carry it; every such amount is a normal number at or below
   --  -1.0, so equal ids compare equal. Calc_Id answers zero for any
   --  other amount.
   function Calc_Amount (Id : Natural) return Float
   with Inline, Pre => Is_Local_Id (Id);
   function Calc_Id (Amount : Float) return Natural with Inline;

   ---------------------------------------------------------------------
   --  The registry
   ---------------------------------------------------------------------

   --  A new, empty arena; Global_Values when Max_Live_Arenas are open.
   function Open return Value_Arena;

   --  Arena's number free again, the hooks told; Arena is Global_Values
   --  after it. Releasing Global_Values does nothing.
   procedure Release (Arena : in out Value_Arena);

   --  What Arena holds freed and its budget given back, the hooks told;
   --  it stays open under its number. For a scratch arena whose ids no
   --  one keeps.
   procedure Empty (Arena : Value_Arena);

   function Is_Open (Arena : Value_Arena) return Boolean;
   function Live_Arenas return Natural with Inline;

   --  Whether Arena, open, takes Bytes more within Max_Arena_Bytes;
   --  counted when it does, a refusal counted when it does not.
   function Charge (Arena : Value_Arena; Bytes : Natural) return Boolean;
   --  Whether Arena, open, takes one more entry where it holds Held of
   --  that kind (within Max_Arena_Values) costing Bytes (Charge); a
   --  refusal counted either way.
   function Take (Arena : Value_Arena; Held, Bytes : Natural) return Boolean;

   function Charged_Bytes (Arena : Value_Arena) return Natural;
   function Refusals (Arena : Value_Arena) return Natural;

   --  What Arena's region of resolved styles holds (Adi.Resolved_Styles,
   --  which keeps it and reports it here as it grows): its entries, and
   --  the bytes of the blocks they sit in; and those of every open arena
   --  together. A release takes them to zero.
   procedure Count_Resolved (Arena : Arena_Number; Entries, Bytes : Natural);
   function Resolved_Entries (Arena : Value_Arena) return Natural;
   function Resolved_Bytes (Arena : Value_Arena) return Natural;
   function All_Resolved_Entries return Natural;
   function All_Resolved_Bytes return Natural;

   --  Called with each arena as it is released, after its number is
   --  free: Adi.CSS_Styles, Adi.CSS_Calc and Adi.Resolved_Styles free
   --  what they hold for it. They register at elaboration; past
   --  Max_Release_Hooks, the precondition fails.
   type Release_Hook is access procedure (Arena : Arena_Number);
   Max_Release_Hooks : constant := 3;
   procedure Add_Release_Hook (Hook : not null Release_Hook)
   with Pre => Hook_Count < Max_Release_Hooks;
   function Hook_Count return Natural;

private

   type Write_Scope (Arena : Value_Arena) is
     new Ada.Finalization.Limited_Controlled with record
      Saved : Value_Arena := Global_Values;
   end record;

   overriding procedure Initialize (S : in out Write_Scope);
   overriding procedure Finalize (S : in out Write_Scope);

   use type Interfaces.Unsigned_32;

   function To_Bits is new Ada.Unchecked_Conversion (Float, Interfaces.Unsigned_32);
   function To_Float is new Ada.Unchecked_Conversion (Interfaces.Unsigned_32, Float);

   --  The bits of -1.0.
   Calc_Base : constant Interfaces.Unsigned_32 := 16#BF80_0000#;

   function Calc_Amount (Id : Natural) return Float is
     (To_Float (Calc_Base + Interfaces.Unsigned_32 (Id - Local_Bit)));

   function Calc_Id (Amount : Float) return Natural is
     (if not (Amount < 0.0)
        or else To_Bits (Amount) < Calc_Base + Arena_Unit
        or else To_Bits (Amount) - Calc_Base >= Local_Bit
      then 0
      else Natural (To_Bits (Amount) - Calc_Base) + Local_Bit);

   Live : Natural := 0;

   function Live_Arenas return Natural is (Live);

end Adi.Value_Arenas;
