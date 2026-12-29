--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;
with Adi.Build_Target;
with Adi.Value_Arenas;

package body Adi.Widget.Html_View.Documents is

   procedure Free is new Ada.Unchecked_Deallocation
     (Document_State, Document_Access);

   function Allocate return Document_Access is (new Document_State);

   --  Frees a document whatever it holds: one dropped for a failure may
   --  hold containers it left busy, which raise as they are finalized,
   --  a vector after giving back its elements. What such a map holds is
   --  lost. Its value arena goes first, and goes whatever the rest does.
   procedure Release (Doc : in out Document_Access) is
   begin
      if Doc /= null then
         Adi.Value_Arenas.Release (Doc.Values);
      end if;
      Free (Doc);
   exception
      when others =>
         Doc := null;
   end Release;

   procedure Release_Dead (Owner : in out Document_Owner) is
   begin
      while Owner.Dead /= null loop
         declare
            Doc : Document_Access := Owner.Dead;
         begin
            Owner.Dead := Doc.Next_Dead;
            Release (Doc);
         end;
      end loop;
   end Release_Dead;

   --  A spare made again; none, out of memory, until the next Replace.
   procedure Make_Spare (Owner : in out Document_Owner) is
   begin
      if Owner.Spare = null then
         Owner.Spare := Allocate;
      end if;
   exception
      when Storage_Error =>
         null;
   end Make_Spare;

   procedure Open (Owner : in out Document_Owner) is
   begin
      Owner.View.Doc := Allocate;
      Make_Spare (Owner);
   end Open;

   procedure Close (Owner : in out Document_Owner) is
   begin
      Release (Owner.View.Doc);
      Release (Owner.Spare);
      Release_Dead (Owner);
   end Close;

   procedure Ensure (Owner : in out Document_Owner) is
   begin
      if Owner.View.Doc = null then
         Owner.View.Doc := Allocate;
      end if;
   end Ensure;

   procedure Replace (Owner : in out Document_Owner) is
      Old : Document_Access := Owner.View.Doc;
   begin
      Owner.View.Doc := null;
      Owner.Generation := Owner.Generation + 1;
      if Old /= null then
         if Owner.Borrows > 0 then
            Old.Dead := True;
            Old.Next_Dead := Owner.Dead;
            Owner.Dead := Old;
         else
            Release (Old);
         end if;
      end if;
      if Owner.Spare /= null then
         Owner.View.Doc := Owner.Spare;
         Owner.Spare := null;
      else
         Owner.View.Doc := Allocate;
      end if;
      Make_Spare (Owner);
   end Replace;

   procedure Check_Unreplaced (Owner : Document_Owner; Lent : Document_Generation) is
   begin
      if Owner.Generation /= Lent then
         raise Program_Error with "Html_View: its document was replaced under its work";
      end if;
   end Check_Unreplaced;

   overriding procedure Initialize (B : in out Borrow) is
   begin
      Pin_Widget (B.Owner.View.all, B.View_Id);
      B.Outermost := B.Owner.Borrows = 0;
      B.Owner.Borrows := B.Owner.Borrows + 1;
      if B.Outermost then
         --  The document's depth may overflow the stack.
         Adi.Build_Target.Reserve_Handler_Stack;
      end if;
   end Initialize;

   --  The pin goes last: the view may go with it.
   overriding procedure Finalize (B : in out Borrow) is
      Id : constant Widget_Stores.Object_Id := B.View_Id;
   begin
      B.View_Id := Widget_Stores.Null_Id;
      if B.Outermost then
         B.Owner.Borrows := 0;
         Release_Dead (B.Owner.all);
      elsif B.Owner.Borrows > 0 then
         B.Owner.Borrows := B.Owner.Borrows - 1;
      end if;
      Unpin_Widget (Id);
   end Finalize;

end Adi.Widget.Html_View.Documents;
