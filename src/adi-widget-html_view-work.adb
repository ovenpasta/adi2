--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Build_Profile;

package body Adi.Widget.Html_View.Work is

   --  What a unit of each phase weighs: about the time one takes, in
   --  float steps (callgrind, the release build: a unit of any phase
   --  comes to 34 to 94 instructions across the pages measured).
   --  A look-up entry's on floods of stray end tags, where each is a
   --  tag read; a node made, and a unit of the cascades, layout and the
   --  float queries, on three saved pages.
   Weights : constant Phase_Units :=
     [Parse_Phase   => 12,
      Node_Phase    => 330,
      Cascade_Phase => 6,
      Layout_Phase  => 640,
      Run_Phase     => 160,
      Float_Phase   => 1];

   function Weight (Phase : Work_Phase) return Long_Long_Integer is (Weights (Phase));

   function Size_Budget (Size : Long_Long_Integer) return Long_Long_Integer is
     (Long_Long_Integer'Max (Min_Document_Work, Document_Work_Factor * Size));

   --  The budget Self's documents are given for Size.
   function Budget_Of (Self : Html_View; Size : Long_Long_Integer) return Long_Long_Integer is
     (if Adi.Build_Profile.Is_Development and then Self.Test_Work_Budget > 0
      then Self.Test_Work_Budget else Size_Budget (Size));

   procedure Start_Load (Self : in out Html_View) is
   begin
      Self.Doc.Work := 0;
      Self.Doc.Work_Units := [others => 0];
      Self.Doc.Work_Size := 0;
      Self.Doc.Work_Budget := Budget_Of (Self, 0);
      Self.Doc.Work_Fixed := Adi.Build_Profile.Is_Development and then Self.Test_Work_Budget > 0;
   end Start_Load;

   procedure Fix_Budget (Self : in out Html_View; Sheet_Bytes : Natural) is
      Text_Bytes : Long_Long_Integer := 0;
   begin
      for I in 1 .. Natural (Self.Doc.Nodes.Length) loop
         declare
            N : Node renames Self.Doc.Nodes.Constant_Reference (I).Element.all;
         begin
            if N.Kind = Text_Node then
               Text_Bytes := Text_Bytes + Long_Long_Integer (Length (N.Text));
            end if;
         end;
      end loop;
      Self.Doc.Work_Size :=
        Long_Long_Integer (Self.Doc.Nodes.Length)
        + Text_Bytes / Text_Bytes_Per_Unit
        + Long_Long_Integer (Sheet_Bytes) / Text_Bytes_Per_Unit;
      Self.Doc.Work_Budget := Budget_Of (Self, Self.Doc.Work_Size);
      Self.Doc.Work_Fixed := True;
   end Fix_Budget;

   procedure Start_Layout (Self : in out Html_View) is
   begin
      Self.Doc.Work := 0;
      Self.Doc.Work_Units := [others => 0];
   end Start_Layout;

   procedure End_Load (Self : in out Html_View) is
   begin
      Self.Stats.Load_Work := Self.Doc.Work;
      Self.Load_Units := Self.Doc.Work_Units;
   end End_Load;

   procedure End_Layout (Self : in out Html_View) is
   begin
      Self.Stats.Layout_Work := Self.Doc.Work;
      Self.Layout_Units := Self.Doc.Work_Units;
   end End_Layout;

   --  Doc's work has passed its budget: before the budget is fixed, that
   --  of the nodes the parse has made so far, which Doc's size is at
   --  least; past it, Work_Exhausted.
   procedure Exhaust (Doc : not null Document_Access) is
   begin
      raise Work_Exhausted with
        "Html_View: the document's work passed its budget of" & Doc.Work_Budget'Image;
   end Exhaust;

   procedure Over (Doc : not null Document_Access)
     with No_Inline;

   procedure Over (Doc : not null Document_Access) is
   begin
      if not Doc.Work_Fixed then
         Doc.Work_Budget := Size_Budget (Long_Long_Integer (Doc.Nodes.Length));
         if Doc.Work <= Doc.Work_Budget then
            return;
         end if;
      end if;
      Exhaust (Doc);
   end Over;

   procedure Charge
     (Doc   : not null Document_Access;
      Phase : Work_Phase;
      Units : Natural) is
   begin
      if Adi.Build_Profile.Is_Development then
         Doc.Work_Units (Phase) := Doc.Work_Units (Phase) + Long_Long_Integer (Units);
      end if;
      Doc.Work := Doc.Work + Long_Long_Integer (Units) * Weights (Phase);
      if Doc.Work > Doc.Work_Budget then
         Over (Doc);
      end if;
   end Charge;

   procedure Charge_Long
     (Doc   : not null Document_Access;
      Phase : Work_Phase;
      Units : Long_Long_Integer) is
   begin
      if Adi.Build_Profile.Is_Development then
         Doc.Work_Units (Phase) := Doc.Work_Units (Phase) + Units;
      end if;
      Doc.Work := Doc.Work + Units * Weights (Phase);
      if Doc.Work > Doc.Work_Budget then
         Over (Doc);
      end if;
   end Charge_Long;

   function Steps_Left
     (Doc      : not null Document_Access;
      Phase    : Work_Phase;
      Per_Step : Positive) return Natural
   is
      Left : constant Long_Long_Integer :=
        Long_Long_Integer'Max (0, Doc.Work_Budget - Doc.Work)
        / (Long_Long_Integer (Per_Step) * Weights (Phase)) + 1;
   begin
      return Natural (Long_Long_Integer'Min (Left, Long_Long_Integer (Natural'Last)));
   end Steps_Left;

end Adi.Widget.Html_View.Work;
