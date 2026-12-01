--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Finalization;

--  The owner of a view's documents: the one place they are made and
--  freed. A document is lent to the work that reads, lays out or draws
--  it through a Borrow; one dropped while lent (Replace) is marked dead
--  and kept until the outermost borrow ends, so what that work still
--  holds stays readable.
private package Adi.Widget.Html_View.Documents is

   --  The owner's document and spare, made; with Close, all it holds
   --  freed, a document a failure left with busy containers among them.
   --  Close is not reached while the document is lent: a Borrow pins
   --  the view.
   procedure Open (Owner : in out Document_Owner);
   procedure Close (Owner : in out Document_Owner);

   --  A new, empty document in place of Owner.View.Doc, the spare taken
   --  when there is one: the old one freed, or, while borrowed, marked
   --  dead and freed when the outermost borrow ends. Generation moves.
   --  Out of memory with no spare, Storage_Error, Owner.View.Doc null.
   procedure Replace (Owner : in out Document_Owner);

   --  A new, empty document when Owner.View.Doc is null, as two
   --  Replace out of memory in a row may leave it; Storage_Error if
   --  there is still no memory.
   procedure Ensure (Owner : in out Document_Owner);

   --  Whether the document is lent.
   function Busy (Owner : Document_Owner) return Boolean is (Owner.Borrows > 0);

   function Generation (Owner : Document_Owner) return Document_Generation is
     (Owner.Generation);

   --  Stale use: Program_Error when the document was replaced since
   --  Generation answered Lent, as an application callback that got past
   --  Document_Busy would have done to the work that called it.
   procedure Check_Unreplaced (Owner : Document_Owner; Lent : Document_Generation);

   --  The document lent for the life of the object, released on normal
   --  exit and on exception, and the view pinned for as long (Pin_Widget):
   --  a callback under the work may destroy the view, whose free waits.
   --  The outermost borrow ends them all: a stack overflow may have left
   --  no room to finalize the inner ones.
   type Borrow (Owner : not null access Document_Owner) is
     new Ada.Finalization.Limited_Controlled with private;

private

   type Borrow (Owner : not null access Document_Owner) is
     new Ada.Finalization.Limited_Controlled with record
      Outermost : Boolean := False;
      View_Id   : Widget_Stores.Object_Id := Widget_Stores.Null_Id;
   end record;

   overriding procedure Initialize (B : in out Borrow);
   overriding procedure Finalize (B : in out Borrow);

end Adi.Widget.Html_View.Documents;
