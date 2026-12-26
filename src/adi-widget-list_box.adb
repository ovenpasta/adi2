--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with System;
with Adi.SDL.Events;  use Adi.SDL.Events;
with Adi.Layout_Util;  use Adi.Layout_Util;

package body Adi.Widget.List_Box is

   use type System.Address;

   Default_Row_Height : constant Pixel_Type := 24.0;

   function To_Widget_Access (Row : Row_Widget_Access) return Widget_Access is
      P : constant access Widget'Class := Row.all'Unchecked_Access;
   begin
      return Widget_Access (P);
   end To_Widget_Access;

   function Get_Grid_Cols (W : List_Box_Widget'Class) return Natural is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
   begin
      return Natural (Style.Grid_Columns);
   end Get_Grid_Cols;

   --  Row Index while it is alive and still a child of W, else null.
   function Row_At
     (W : List_Box_Widget'Class; Index : Positive) return Row_Widget_Access
   is
      Ptr : Widget_Access;
   begin
      if Index > Natural (W.Rows.Length) then
         return null;
      end if;
      Ptr := Widget_Stores.Get (W.Rows.Element (Index).Id);
      if Ptr = null or else Ptr.Parent = null
        or else Ptr.Parent.all'Address /= W'Address
      then
         return null;
      end if;
      return Row_Widget_Access (Ptr);
   end Row_At;

   function Row_Participates
     (W : List_Box_Widget'Class; Index : Positive) return Boolean
   is
      Row : constant Row_Widget_Access := Row_At (W, Index);
   begin
      return Row /= null and then Widget_Participates (Row.all);
   end Row_Participates;

   function Participating_Row_Count (W : List_Box_Widget'Class) return Natural is
      Count : Natural := 0;
   begin
      for I in 1 .. Natural (W.Rows.Length) loop
         if Row_Participates (W, I) then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Participating_Row_Count;

   function Is_Mod_Active (Mods : SDL_Keymod; Mask : SDL_Keymod) return Boolean is
   begin
      return (Mods and Mask) /= 0;
   end Is_Mod_Active;

   procedure Fire_Selection_Changed (W : in out List_Box_Widget) is
      H : constant Widget_Handle := Get_Handle (W);
      procedure Call (CB : Selection_Changed_Callback) is
      begin CB (H); end Call;
      procedure Emit is new Selection_Changed_Signals.For_Each (Call);
   begin
      Emit (W.Selection_Changed);
   end Fire_Selection_Changed;

   procedure Sync_Row_Selection_State (W : in out List_Box_Widget) is
   begin
      for I in 1 .. Natural (W.Rows.Length) loop
         declare
            Row : constant Row_Widget_Access := Row_At (W, I);
         begin
            if Row /= null then
               Set_Selected (Row.all, W.Selected.Element (I));
            end if;
         end;
      end loop;
   end Sync_Row_Selection_State;

   function Main_Content_Box (W : List_Box_Widget) return Rectangle is
   begin
      return Get_Content_Box (W);
   end Main_Content_Box;

   function Row_Index_At (W : List_Box_Widget; X, Y : Pixel_Type) return Natural is
      Content : constant Rectangle := Main_Content_Box (W);
   begin
      if Y < Content.Y or else Y > Content.Y + Content.Height then
         return 0;
      end if;

      if Get_Grid_Cols (W) > 1 and then Natural (W.Cell_Rects.Length) > 0 then
         --  Grid mode: check cached cell rectangles.
         declare
            Local_X : constant Pixel_Type :=
              X - Content.X + Get_Scroll_Offset_X (W);
            Local_Y : constant Pixel_Type := Y - Content.Y + Get_Scroll_Offset_Y (W);
         begin
            for I in 1 .. Natural (W.Cell_Rects.Length) loop
               declare
                  R : constant Rectangle := W.Cell_Rects.Element (I);
               begin
                  if Row_Participates (W, I)
                    and then Local_X >= R.X and then Local_X <= R.X + R.Width
                    and then Local_Y >= R.Y and then Local_Y <= R.Y + R.Height
                  then
                     return I;
                  end if;
               end;
            end loop;
         end;
      else
         --  Vertical mode: only check Y coordinate.
         declare
            Style   : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
            R_Gap   : constant Pixel_Type := Get_Row_Gap (Style.Gap);
            Cursor  : Pixel_Type := 0.0;
            Local_Y : constant Pixel_Type := Y - Content.Y + Get_Scroll_Offset_Y (W);
         begin
            for I in 1 .. Natural (W.Rows.Length) loop
               if Row_Participates (W, I) then
                  declare
                     H : constant Pixel_Type := W.Row_Heights.Element (I);
                  begin
                     if Local_Y >= Cursor and then Local_Y <= Cursor + H then
                        return I;
                     end if;
                     Cursor := Cursor + H + R_Gap;
                  end;
               end if;
            end loop;
         end;
      end if;

      return 0;
   end Row_Index_At;

   procedure Select_Only (W : in out List_Box_Widget; Index : Positive) is
      Changed : Boolean := False;
   begin
      for I in 1 .. Natural (W.Selected.Length) loop
         declare
            New_Value : constant Boolean := I = Index;
         begin
            if W.Selected.Element (I) /= New_Value then
               W.Selected.Replace_Element (I, New_Value);
               Changed := True;
            end if;
         end;
      end loop;

      if Changed then
         Sync_Row_Selection_State (W);
         Fire_Selection_Changed (W);
      end if;
   end Select_Only;

   procedure Select_Range
     (W          : in out List_Box_Widget;
      Start_Row  : Positive;
      End_Row    : Positive;
      Clear_First : Boolean := True)
   is
      Lo : constant Positive := Positive'Min (Start_Row, End_Row);
      Hi : constant Positive := Positive'Max (Start_Row, End_Row);
      Changed : Boolean := False;
   begin
      for I in 1 .. Natural (W.Selected.Length) loop
         declare
            In_Range : constant Boolean := I >= Lo and then I <= Hi;
            New_Value : constant Boolean :=
              (if Clear_First then In_Range else W.Selected.Element (I) or else In_Range);
         begin
            if W.Selected.Element (I) /= New_Value then
               W.Selected.Replace_Element (I, New_Value);
               Changed := True;
            end if;
         end;
      end loop;

      if Changed then
         Sync_Row_Selection_State (W);
         Fire_Selection_Changed (W);
      end if;
   end Select_Range;

   procedure Move_Current
     (W            : in out List_Box_Widget;
      Step         : Integer;
      Shift_Select : Boolean;
      Ctrl_Move    : Boolean)
   is
      Count : constant Natural := Natural (W.Rows.Length);
      Old_Current : Natural := W.Current_Row;
      Direction : constant Integer := (if Step < 0 then -1 else 1);
      Remaining : Natural := abs Step;
      Probe     : Integer;
      Landed    : Natural := 0;
      New_Row : Positive;
   begin
      if Count = 0 then
         return;
      end if;

      if Old_Current = 0 then
         Old_Current := 1;
      end if;

      --  Walk index by index, counting down one step per participating row
      --  met, and settle on the last one reached.
      Probe := Integer (Old_Current);
      if Row_Participates (W, Old_Current) then
         Landed := Old_Current;
      end if;

      while Remaining > 0 loop
         Probe := Probe + Direction;
         exit when Probe < 1 or else Probe > Count;
         if Row_Participates (W, Positive (Probe)) then
            Landed := Probe;
            Remaining := Remaining - 1;
         end if;
      end loop;

      --  The current row is hidden and the step's direction offers nothing:
      --  take the nearest participating row the other way, so a cursor left
      --  on a hidden row still has somewhere to go.
      if Landed = 0 then
         Probe := Integer (Old_Current);
         loop
            Probe := Probe - Direction;
            exit when Probe < 1 or else Probe > Count;
            if Row_Participates (W, Positive (Probe)) then
               Landed := Probe;
               exit;
            end if;
         end loop;
      end if;

      if Landed = 0 then
         return;
      end if;

      New_Row := Positive (Landed);
      W.Current_Row := Natural (New_Row);

      if W.Mode = No_Selection then
         Ensure_Row_Visible (W, New_Row);
         Mark_Dirty (W);
         return;
      end if;

      case W.Mode is
         when No_Selection =>
            null;

         when Single_Selection =>
            Select_Only (W, New_Row);
            W.Anchor_Row := Natural (New_Row);

         when Multi_Selection =>
            if Shift_Select then
               if W.Anchor_Row = 0 then
                  W.Anchor_Row := Old_Current;
               end if;
               Select_Range (W, Positive (W.Anchor_Row), New_Row);
            elsif Ctrl_Move then
               null;
            else
               Select_Only (W, New_Row);
               W.Anchor_Row := Natural (New_Row);
            end if;

         when Range_Selection =>
            if Shift_Select then
               if W.Anchor_Row = 0 then
                  W.Anchor_Row := Old_Current;
               end if;
               Select_Range
                 (W,
                  Start_Row   => Positive (W.Anchor_Row),
                  End_Row     => New_Row,
                  Clear_First => True);
            else
               Select_Only (W, New_Row);
               W.Anchor_Row := Natural (New_Row);
            end if;
      end case;

      Ensure_Row_Visible (W, New_Row);
      Mark_Dirty (W);
   end Move_Current;

   ---------------
   -- Construct --
   ---------------

   procedure Construct (W : in out List_Box_Widget) is
   begin
      Set_Flag (W, Clickable, True);
      Set_Flag (W, Focusable, True);
      Set_Flag (W, Scrollable_Y, True);
   end Construct;

   package Construction is new Setup_Level (List_Box_Widget, Construct);
   pragma Unreferenced (Construction);

   function Create_Handle return List_Box_Handle is
      Result : constant List_Box_Widget_Access := new List_Box_Widget;
      P      : constant access Widget'Class := Result.all'Unchecked_Access;
   begin
      Register_Widget (Widget_Access (P));
      return (Id => Get_Handle (Result.all).Id);
   end Create_Handle;

   ----------------------
   -- Handle bridge --
   ----------------------

   function To_Widget_Handle (H : List_Box_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_List_Box (H : Widget_Handle) return List_Box_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in List_Box_Widget'Class then
         return (Id => H.Id);
      end if;
      return Null_List_Box_Handle;
   end Try_As_List_Box;

   function Is_Valid (H : List_Box_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : List_Box_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles
     (H : List_Box_Handle; Styles : Part_Style_Array)
   is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   procedure Append_Row (W : in out List_Box_Widget; Row : Row_Widget_Access) is
   begin
      if Row = null then
         return;
      end if;

      Add_Child (W, To_Widget_Access (Row));
      W.Rows.Append (Get_Handle (Row.all));
      W.Selected.Append (False);
      W.Row_Heights.Append (Default_Row_Height);

      if W.Current_Row = 0 then
         W.Current_Row := 1;
         W.Anchor_Row := 1;
      end if;

      Mark_Dirty (W);
   end Append_Row;

   procedure Clear_Rows (W : in out List_Box_Widget) is
   begin
      for I in reverse 1 .. Natural (W.Rows.Length) loop
         declare
            Row : constant Row_Widget_Access := Row_At (W, I);
         begin
            if Row /= null then
               Remove_Child (W, To_Widget_Access (Row));
            end if;
         end;
      end loop;

      W.Rows.Clear;
      W.Selected.Clear;
      W.Row_Heights.Clear;
      W.Cell_Rects.Clear;
      Set_Scroll_Offset_Y (W, 0.0);
      W.Current_Row := 0;
      W.Anchor_Row := 0;
      W.Hovered_Row := 0;
      Mark_Dirty (W);
      Fire_Selection_Changed (W);
   end Clear_Rows;

   function Row_Count (W : List_Box_Widget) return Natural is
   begin
      return Natural (W.Rows.Length);
   end Row_Count;

   function Get_Row (W : List_Box_Widget; Index : Positive) return Row_Widget_Access is
   begin
      return Row_At (W, Index);
   end Get_Row;

   function Get_Row_Handle
     (W : List_Box_Widget; Index : Positive) return Widget_Handle
   is
      Row : constant Row_Widget_Access := Get_Row (W, Index);
   begin
      if Row = null then
         return Null_Handle;
      end if;
      return Get_Handle (Row.all);
   end Get_Row_Handle;

   procedure Set_Scroll_Offset (W : in out List_Box_Widget; Offset : Pixel_Type) is
   begin
      Set_Scroll_Offset_Y (W, Offset);
   end Set_Scroll_Offset;

   function Get_Scroll_Offset (W : List_Box_Widget) return Pixel_Type is
   begin
      return Get_Scroll_Offset_Y (W);
   end Get_Scroll_Offset;

   function Get_Content_Height (W : List_Box_Widget) return Pixel_Type is
   begin
      return Get_Scroll_Content_Height (W);
   end Get_Content_Height;

   procedure Scroll_By (W : in out List_Box_Widget; Delta_Y : Pixel_Type) is
   begin
      Scroll_By_Y (W, Delta_Y);
   end Scroll_By;

   procedure Ensure_Row_Visible (W : in out List_Box_Widget; Index : Positive) is
      Content : constant Rectangle := Main_Content_Box (W);
      Row_Top : Pixel_Type;
      Row_Bot : Pixel_Type;
   begin
      if Index > Natural (W.Rows.Length)
        or else not Row_Participates (W, Index)
      then
         return;
      end if;

      if Index <= Natural (W.Cell_Rects.Length) then
         declare
            R : constant Rectangle := W.Cell_Rects.Element (Index);
         begin
            Row_Top := R.Y;
            Row_Bot := R.Y + R.Height;
         end;
      else
         --  Fallback: accumulate from row heights.
         declare
            Style  : Resolved_Style renames
              Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
            R_Gap  : constant Pixel_Type := Get_Row_Gap (Style.Gap);
            Cursor : Pixel_Type := 0.0;
         begin
            for I in 1 .. Index - 1 loop
               if Row_Participates (W, I) then
                  Cursor := Cursor + W.Row_Heights.Element (I) + R_Gap;
               end if;
            end loop;
            Row_Top := Cursor;
            Row_Bot := Cursor + W.Row_Heights.Element (Index);
         end;
      end if;

      if Row_Top < Get_Scroll_Offset_Y (W) then
         Set_Scroll_Offset_Y (W, Row_Top);
      elsif Row_Bot > Get_Scroll_Offset_Y (W) + Content.Height then
         Set_Scroll_Offset_Y (W, Row_Bot - Content.Height);
      end if;
   end Ensure_Row_Visible;

   procedure Set_Selection_Mode (W : in out List_Box_Widget; Mode : Selection_Mode) is
   begin
      if W.Mode = Mode then
         return;
      end if;

      W.Mode := Mode;
      if Mode = No_Selection then
         Clear_Selection (W);
      elsif
        (Mode = Single_Selection or else Mode = Range_Selection)
        and then W.Current_Row > 0
      then
         Select_Only (W, Positive (W.Current_Row));
      end if;
      Mark_Dirty (W);
   end Set_Selection_Mode;

   function Get_Selection_Mode (W : List_Box_Widget) return Selection_Mode is
   begin
      return W.Mode;
   end Get_Selection_Mode;

   procedure Clear_Selection (W : in out List_Box_Widget) is
      Changed : Boolean := False;
   begin
      for I in 1 .. Natural (W.Selected.Length) loop
         if W.Selected.Element (I) then
            W.Selected.Replace_Element (I, False);
            Changed := True;
         end if;
      end loop;

      if Changed then
         Sync_Row_Selection_State (W);
         Fire_Selection_Changed (W);
      end if;
   end Clear_Selection;

   procedure Select_Row (W : in out List_Box_Widget; Index : Positive) is
   begin
      if Index > Natural (W.Rows.Length) then
         return;
      end if;

      W.Current_Row := Natural (Index);
      W.Anchor_Row := Natural (Index);

      case W.Mode is
         when No_Selection =>
            null;
         when Single_Selection =>
            Select_Only (W, Index);
         when Multi_Selection =>
            if not W.Selected.Element (Index) then
               W.Selected.Replace_Element (Index, True);
               Sync_Row_Selection_State (W);
               Fire_Selection_Changed (W);
            end if;
         when Range_Selection =>
            Select_Only (W, Index);
      end case;

      Ensure_Row_Visible (W, Index);
      Mark_Dirty (W);
   end Select_Row;

   procedure Toggle_Row_Selected (W : in out List_Box_Widget; Index : Positive) is
   begin
      if W.Mode /= Multi_Selection or else Index > Natural (W.Rows.Length) then
         return;
      end if;

      W.Selected.Replace_Element (Index, not W.Selected.Element (Index));
      W.Current_Row := Natural (Index);
      W.Anchor_Row := Natural (Index);
      Sync_Row_Selection_State (W);
      Fire_Selection_Changed (W);
      Ensure_Row_Visible (W, Index);
      Mark_Dirty (W);
   end Toggle_Row_Selected;

   function Is_Row_Selected (W : List_Box_Widget; Index : Positive) return Boolean is
   begin
      if Index <= Natural (W.Selected.Length) then
         return W.Selected.Element (Index);
      end if;
      return False;
   end Is_Row_Selected;

   function Get_Selected_Count (W : List_Box_Widget) return Natural is
      Count : Natural := 0;
   begin
      for I in 1 .. Natural (W.Selected.Length) loop
         if W.Selected.Element (I) then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Get_Selected_Count;

   procedure Set_Current_Row (W : in out List_Box_Widget; Index : Positive) is
   begin
      if Index > Natural (W.Rows.Length) then
         return;
      end if;

      W.Current_Row := Natural (Index);
      Ensure_Row_Visible (W, Index);
      Mark_Dirty (W);
   end Set_Current_Row;

   function Get_Current_Row (W : List_Box_Widget) return Natural is
   begin
      return W.Current_Row;
   end Get_Current_Row;

   procedure Connect_Item_Clicked
     (W  : in out List_Box_Widget;
      CB : Item_Clicked_Callback) is
   begin
      W.Item_Clicked.Connect (CB);
   end Connect_Item_Clicked;

   function Connect_Item_Clicked
     (W  : in out List_Box_Widget;
      CB : Item_Clicked_Callback)
      return Item_Clicked_Signals.Connection_Id is
   begin
      return W.Item_Clicked.Connect (CB);
   end Connect_Item_Clicked;

   procedure Disconnect_Item_Clicked
     (W : in out List_Box_Widget; Id : Item_Clicked_Signals.Connection_Id) is
   begin
      W.Item_Clicked.Disconnect (Id);
   end Disconnect_Item_Clicked;

   procedure Connect_Item_Activated
     (W  : in out List_Box_Widget;
      CB : Item_Activated_Callback) is
   begin
      W.Item_Activated.Connect (CB);
   end Connect_Item_Activated;

   function Connect_Item_Activated
     (W  : in out List_Box_Widget;
      CB : Item_Activated_Callback)
      return Item_Activated_Signals.Connection_Id is
   begin
      return W.Item_Activated.Connect (CB);
   end Connect_Item_Activated;

   procedure Disconnect_Item_Activated
     (W : in out List_Box_Widget; Id : Item_Activated_Signals.Connection_Id) is
   begin
      W.Item_Activated.Disconnect (Id);
   end Disconnect_Item_Activated;

   procedure Connect_Selection_Changed
     (W  : in out List_Box_Widget;
      CB : Selection_Changed_Callback) is
   begin
      W.Selection_Changed.Connect (CB);
   end Connect_Selection_Changed;

   function Connect_Selection_Changed
     (W  : in out List_Box_Widget;
      CB : Selection_Changed_Callback)
      return Selection_Changed_Signals.Connection_Id is
   begin
      return W.Selection_Changed.Connect (CB);
   end Connect_Selection_Changed;

   procedure Disconnect_Selection_Changed
     (W : in out List_Box_Widget;
      Id : Selection_Changed_Signals.Connection_Id) is
   begin
      W.Selection_Changed.Disconnect (Id);
   end Disconnect_Selection_Changed;

   overriding procedure Build_Items (W : in out List_Box_Widget) is
   begin
      if Item_Count (W) = 0 then
         Add_Item (W, Make_Panel (Main_Part, W.Geometry, 0));
      end if;
      W.Items.Reference (Panel_Idx).Geometry := W.Geometry;
   end Build_Items;

   overriding procedure Layout (W : in out List_Box_Widget) is
      Content : constant Rectangle := Main_Content_Box (W);
      Style   : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      R_Gap   : constant Pixel_Type := Get_Row_Gap (Style.Gap);
      C_Gap   : constant Pixel_Type := Get_Column_Gap (Style.Gap);
      Cols    : constant Natural := Natural (Style.Grid_Columns);
      N       : constant Natural := Natural (W.Rows.Length);
      Row_H   : Pixel_Type;
   begin
      if Natural (W.Row_Heights.Length) /= N then
         W.Row_Heights.Clear;
         for I in 1 .. N loop
            W.Row_Heights.Append (Default_Row_Height);
         end loop;
      end if;

      --  Measure the rows that take part; the rest take no height.
      for I in 1 .. N loop
         declare
            Row  : constant Row_Widget_Access := Row_At (W, I);
            Pref : Size_2D;
         begin
            if Row = null or else not Widget_Participates (Row.all) then
               Row_H := 0.0;
            else
               Pref := Get_Preferred_Size (Row.all);
               Row_H := (if Pref.Height > 0.0 then Pref.Height else Default_Row_Height);
            end if;
            W.Row_Heights.Replace_Element (I, Row_H);
         end;
      end loop;

      if Cols > 1 and then N > 0 then
         declare
            Ctx : constant Grid_Layout_Context :=
              (Container          => (X => 0.0, Y => 0.0,
                                      Width => Content.Width,
                                      Height => Content.Height),
               Columns            => Cols,
               Explicit_Rows      => 0,
               Row_Gap            => R_Gap,
               Column_Gap         => C_Gap,
               Use_Preferred_Floor_X => True,
               Use_Preferred_Floor_Y => True,
               --  Columns from the right in rtl.
               Inline_Direction   => Style.Direction,
               others             => <>);
            Kids : Grid_Child_Info_Array (1 .. N);
         begin
            for I in 1 .. N loop
               declare
                  Active : constant Boolean := Row_Participates (W, I);
               begin
                  Kids (I) := (Active           => Active,
                               Grid_Column      => 0,
                               Grid_Row         => 0,
                               Grid_Column_Span => 1,
                               Grid_Row_Span    => 1,
                               Min_Width        =>
                                 (if Active
                                  then Least_Size (Row_At (W, I).all).Width
                                  else 0.0),
                               Min_Height       => 0.0,
                               Pref_Width       => 0.0,
                               Pref_Height      =>
                                 (if Active then W.Row_Heights.Element (I) else 0.0),
                               Computed_X       => 0.0,
                               Computed_Y       => 0.0,
                               Computed_Width   => 0.0,
                               Computed_Height  => 0.0,
                               others           => <>);
               end;
            end loop;

            Compute_Grid_Layout (Ctx, Kids);

            --  Cache cell positions (local to content box) and apply to children.
            W.Cell_Rects.Clear;
            for I in 1 .. N loop
               W.Cell_Rects.Append
                 (Rectangle'(X      => Kids (I).Computed_X,
                             Y      => Kids (I).Computed_Y,
                             Width  => Kids (I).Computed_Width,
                             Height => Kids (I).Computed_Height));

               declare
                  Row : constant Row_Widget_Access := Row_At (W, I);
               begin
                  if Row /= null and then Row_Participates (W, I) then
                     Set_Geometry
                       (Row.all,
                        (X      => Content.X + Kids (I).Computed_X,
                         Y      => Content.Y + Kids (I).Computed_Y,
                         Width  => Kids (I).Computed_Width,
                         Height => Kids (I).Computed_Height));
                     Layout_Child (Row.all);
                  end if;
               end;
            end loop;
         end;
      else
         W.Cell_Rects.Clear;
         declare
            Cursor_Y   : Pixel_Type := Content.Y;
            Rows_Width : constant Pixel_Type := Content.Width;
         begin
            for I in 1 .. N loop
               if not Row_Participates (W, I) then
                  W.Cell_Rects.Append
                    (Rectangle'(X => 0.0, Y => 0.0, Width => 0.0, Height => 0.0));
               else
                  Row_H := W.Row_Heights.Element (I);

                  W.Cell_Rects.Append
                    (Rectangle'(X      => 0.0,
                                Y      => Cursor_Y - Content.Y,
                                Width  => Rows_Width,
                                Height => Row_H));

                  declare
                     Row : constant Row_Widget_Access := Row_At (W, I);
                  begin
                     if Row /= null then
                        Set_Geometry
                          (Row.all,
                           (X      => Content.X,
                            Y      => Cursor_Y,
                            Width  => Rows_Width,
                            Height => Row_H));
                        Layout_Child (Row.all);
                     end if;
                  end;
                  Cursor_Y := Cursor_Y + Row_H + R_Gap;
               end if;
            end loop;
         end;
      end if;
   end Layout;

   overriding procedure On_Mouse_Down
     (W      : in out List_Box_Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      H     : constant Widget_Handle := Get_Handle (W);
      Index : Natural;
      Prev_Current : constant Natural := W.Current_Row;
      Mods  : constant SDL_Keymod := SDL_GetModState;
      Shift : constant Boolean := Is_Mod_Active (Mods, SDL_KMOD_SHIFT);
      Ctrl  : constant Boolean := Is_Mod_Active (Mods, SDL_KMOD_CTRL);
   begin
      if Button /= Left_Button then
         return;
      end if;

      if Handle_Scroll_Mouse_Down (W, X, Y, Button) then
         return;
      end if;

      Index := Row_Index_At (W, X, Y);
      if Index = 0 then
         if W.Mode /= No_Selection then
            Clear_Selection (W);
         end if;
         return;
      end if;

      W.Current_Row := Index;

      case W.Mode is
         when No_Selection =>
            null;

         when Single_Selection =>
            Select_Only (W, Positive (Index));
            W.Anchor_Row := Index;

         when Multi_Selection =>
            if Shift then
               if W.Anchor_Row = 0 then
                  if Prev_Current > 0 then
                     W.Anchor_Row := Prev_Current;
                  else
                     W.Anchor_Row := Index;
                  end if;
               end if;

               Select_Range
                 (W,
                  Start_Row   => Positive (W.Anchor_Row),
                  End_Row     => Positive (Index),
                  Clear_First => not Ctrl);
            elsif Ctrl then
               Toggle_Row_Selected (W, Positive (Index));
            else
               Select_Only (W, Positive (Index));
               W.Anchor_Row := Index;
            end if;

         when Range_Selection =>
            if Shift then
               if W.Anchor_Row = 0 then
                  if Prev_Current > 0 then
                     W.Anchor_Row := Prev_Current;
                  else
                     W.Anchor_Row := Index;
                  end if;
               end if;

               Select_Range
                 (W,
                  Start_Row   => Positive (W.Anchor_Row),
                  End_Row     => Positive (Index),
                  Clear_First => True);
            else
               Select_Only (W, Positive (Index));
               W.Anchor_Row := Index;
            end if;
      end case;

      Ensure_Row_Visible (W, Positive (Index));

      declare
         Idx : constant Positive := Positive (Index);
         procedure Call_Click (CB : Item_Clicked_Callback) is
         begin CB (H, Idx, Clicks); end Call_Click;
         procedure Emit_Click is new Item_Clicked_Signals.For_Each (Call_Click);
      begin
         Emit_Click (W.Item_Clicked);
      end;
      if Clicks >= 2 then
         declare
            Idx : constant Positive := Positive (Index);
            procedure Call_Act (CB : Item_Activated_Callback) is
            begin CB (H, Idx); end Call_Act;
            procedure Emit_Act is new Item_Activated_Signals.For_Each (Call_Act);
         begin
            Emit_Act (W.Item_Activated);
         end;
      end if;

      Mark_Dirty (W);
   end On_Mouse_Down;

   overriding procedure On_Mouse_Wheel
     (W                : in out List_Box_Widget;
      Delta_X, Delta_Y : Pixel_Type)
   is
   begin
      Handle_Scroll_Mouse_Wheel (W, Delta_X, Delta_Y);
   end On_Mouse_Wheel;

   overriding procedure On_Mouse_Move
     (W    : in out List_Box_Widget;
      X, Y : Pixel_Type)
   is
      Hit : constant Natural := Row_Index_At (W, X, Y);
   begin
      Handle_Scroll_Mouse_Move (W, X, Y);

      if Hit /= W.Hovered_Row then
         declare
            Old_Row : constant Row_Widget_Access :=
              (if W.Hovered_Row = 0 then null else Row_At (W, W.Hovered_Row));
            New_Row : constant Row_Widget_Access :=
              (if Hit = 0 then null else Row_At (W, Hit));
         begin
            if Old_Row /= null then
               Set_State (Old_Row.all, State_Hovered, False);
            end if;
            if New_Row /= null then
               Set_State (New_Row.all, State_Hovered, True);
            end if;
         end;
         W.Hovered_Row := Hit;
      end if;
   end On_Mouse_Move;

   overriding procedure On_Mouse_Up
     (W      : in out List_Box_Widget;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      pragma Unreferenced (X, Y);
   begin
      Handle_Scroll_Mouse_Up (W, Button);
   end On_Mouse_Up;

   overriding procedure On_Tick
     (W  : in out List_Box_Widget;
      DT : Duration)
   is
   begin
      Tick_Scroll_Animations (W, DT);
   end On_Tick;

   overriding procedure On_Key_Down
     (W        : in out List_Box_Widget;
      Scancode : SDL_Scancode;
      Key_Mod  : SDL_Keymod;
      Repeat   : Boolean)
   is
      pragma Unreferenced (Repeat);
      Shift : constant Boolean := Is_Mod_Active (Key_Mod, SDL_KMOD_SHIFT);
      Ctrl  : constant Boolean := Is_Mod_Active (Key_Mod, SDL_KMOD_CTRL);
      Count : constant Natural := Natural (W.Rows.Length);
      Live_Count : constant Natural := Participating_Row_Count (W);
      Content : constant Rectangle := Main_Content_Box (W);
      Avg_Row_H : constant Pixel_Type :=
        (if Live_Count > 0
         then Get_Scroll_Content_Height (W) / Pixel_Type (Live_Count)
         else Default_Row_Height);
      Page_Rows : constant Integer :=
        Integer'Max (1, Device_Round (Content.Height / Pixel_Type'Max (1.0, Avg_Row_H)));
      Cols : constant Natural := Get_Grid_Cols (W);
   begin
      if Live_Count = 0 then
         return;
      end if;

      case Scancode is
         when SDL_SCANCODE_LEFT =>
            if Cols > 1 then
               Move_Current (W, -1, Shift, Ctrl);
            end if;
         when SDL_SCANCODE_RIGHT =>
            if Cols > 1 then
               Move_Current (W, 1, Shift, Ctrl);
            end if;
         when SDL_SCANCODE_UP =>
            Move_Current (W, -(Integer'Max (1, Cols)), Shift, Ctrl);
         when SDL_SCANCODE_DOWN =>
            Move_Current (W, Integer'Max (1, Cols), Shift, Ctrl);
         when SDL_SCANCODE_PAGEUP =>
            Move_Current (W, -(Page_Rows * Integer'Max (1, Cols)), Shift, Ctrl);
         when SDL_SCANCODE_PAGEDOWN =>
            Move_Current (W, Page_Rows * Integer'Max (1, Cols), Shift, Ctrl);
         when SDL_SCANCODE_HOME =>
            Move_Current (W, -Integer (Count), Shift, Ctrl);
         when SDL_SCANCODE_END =>
            Move_Current (W, Integer (Count), Shift, Ctrl);
         when others =>
            null;
      end case;
   end On_Key_Down;

   --  The keys that move the selection, its own scrolling among them.
   overriding function Takes_Key
     (W        : List_Box_Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean
   is
      pragma Unreferenced (W, Key_Mod);
   begin
      return Scancode in SDL_SCANCODE_UP | SDL_SCANCODE_DOWN
                       | SDL_SCANCODE_LEFT | SDL_SCANCODE_RIGHT
                       | SDL_SCANCODE_HOME | SDL_SCANCODE_END
                       | SDL_SCANCODE_PAGEUP | SDL_SCANCODE_PAGEDOWN;
   end Takes_Key;

   ---------------------------------------------------------------------------
   --  Handle methods
   ---------------------------------------------------------------------------

   function Resolve_Row_Handle
     (H : Adi.Widget.Widget_Handle) return Row_Widget_Access
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Row_Widget'Class then
         return Row_Widget_Access (Ptr);
      end if;
      return null;
   end Resolve_Row_Handle;

   procedure Append_Row (H : List_Box_Handle; Row : Adi.Widget.Widget_Handle) is
      Ptr       : constant Widget_Access := Widget_Stores.Get (H.Id);
      Typed_Row : constant Row_Widget_Access := Resolve_Row_Handle (Row);
   begin
      if Ptr /= null and then Typed_Row /= null then
         Append_Row (List_Box_Widget (Ptr.all), Typed_Row);
      end if;
   end Append_Row;

   procedure Clear_Rows (H : List_Box_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Clear_Rows (List_Box_Widget (Pin.Ptr.all));
         end;
      end if;
   end Clear_Rows;

   function Row_Count (H : List_Box_Handle) return Natural is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Row_Count (List_Box_Widget (Ptr.all));
      end if;
      return 0;
   end Row_Count;

   function Get_Row_Handle
     (H : List_Box_Handle; Index : Positive) return Widget_Handle
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Row_Handle (List_Box_Widget (Ptr.all), Index);
      end if;
      return Null_Handle;
   end Get_Row_Handle;

   procedure Set_Scroll_Offset (H : List_Box_Handle; Offset : Pixel_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_Scroll_Offset (List_Box_Widget (Pin.Ptr.all), Offset);
         end;
      end if;
   end Set_Scroll_Offset;

   function Get_Scroll_Offset (H : List_Box_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Scroll_Offset (List_Box_Widget (Ptr.all));
      end if;
      return 0.0;
   end Get_Scroll_Offset;

   function Get_Content_Height (H : List_Box_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Content_Height (List_Box_Widget (Ptr.all));
      end if;
      return 0.0;
   end Get_Content_Height;

   procedure Scroll_By (H : List_Box_Handle; Delta_Y : Pixel_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Scroll_By (List_Box_Widget (Pin.Ptr.all), Delta_Y);
         end;
      end if;
   end Scroll_By;

   procedure Ensure_Row_Visible (H : List_Box_Handle; Index : Positive) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Ensure_Row_Visible (List_Box_Widget (Pin.Ptr.all), Index);
         end;
      end if;
   end Ensure_Row_Visible;

   procedure Set_Selection_Mode (H : List_Box_Handle; Mode : Selection_Mode) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Selection_Mode (List_Box_Widget (Ptr.all), Mode);
      end if;
   end Set_Selection_Mode;

   function Get_Selection_Mode (H : List_Box_Handle) return Selection_Mode is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Selection_Mode (List_Box_Widget (Ptr.all));
      end if;
      return No_Selection;
   end Get_Selection_Mode;

   procedure Clear_Selection (H : List_Box_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Clear_Selection (List_Box_Widget (Pin.Ptr.all));
         end;
      end if;
   end Clear_Selection;

   procedure Select_Row (H : List_Box_Handle; Index : Positive) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Select_Row (List_Box_Widget (Pin.Ptr.all), Index);
         end;
      end if;
   end Select_Row;

   procedure Toggle_Row_Selected (H : List_Box_Handle; Index : Positive) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Toggle_Row_Selected (List_Box_Widget (Pin.Ptr.all), Index);
         end;
      end if;
   end Toggle_Row_Selected;

   function Is_Row_Selected (H : List_Box_Handle; Index : Positive)
      return Boolean
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Is_Row_Selected (List_Box_Widget (Ptr.all), Index);
      end if;
      return False;
   end Is_Row_Selected;

   function Get_Selected_Count (H : List_Box_Handle) return Natural is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Selected_Count (List_Box_Widget (Ptr.all));
      end if;
      return 0;
   end Get_Selected_Count;

   procedure Set_Current_Row (H : List_Box_Handle; Index : Positive) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Current_Row (List_Box_Widget (Ptr.all), Index);
      end if;
   end Set_Current_Row;

   function Get_Current_Row (H : List_Box_Handle) return Natural is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Current_Row (List_Box_Widget (Ptr.all));
      end if;
      return 0;
   end Get_Current_Row;

   procedure Connect_Item_Clicked
     (H : List_Box_Handle; CB : Item_Clicked_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Item_Clicked (List_Box_Widget (Ptr.all), CB);
      end if;
   end Connect_Item_Clicked;

   function Connect_Item_Clicked
     (H : List_Box_Handle; CB : Item_Clicked_Callback)
      return Item_Clicked_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Item_Clicked (List_Box_Widget (Ptr.all), CB);
      end if;
      return Item_Clicked_Signals.No_Connection;
   end Connect_Item_Clicked;

   procedure Disconnect_Item_Clicked
     (H : List_Box_Handle; Id : Item_Clicked_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Item_Clicked (List_Box_Widget (Ptr.all), Id);
      end if;
   end Disconnect_Item_Clicked;

   procedure Connect_Item_Activated
     (H : List_Box_Handle; CB : Item_Activated_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Item_Activated (List_Box_Widget (Ptr.all), CB);
      end if;
   end Connect_Item_Activated;

   function Connect_Item_Activated
     (H : List_Box_Handle; CB : Item_Activated_Callback)
      return Item_Activated_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Item_Activated (List_Box_Widget (Ptr.all), CB);
      end if;
      return Item_Activated_Signals.No_Connection;
   end Connect_Item_Activated;

   procedure Disconnect_Item_Activated
     (H : List_Box_Handle; Id : Item_Activated_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Item_Activated (List_Box_Widget (Ptr.all), Id);
      end if;
   end Disconnect_Item_Activated;

   procedure Connect_Selection_Changed
     (H : List_Box_Handle; CB : Selection_Changed_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Selection_Changed (List_Box_Widget (Ptr.all), CB);
      end if;
   end Connect_Selection_Changed;

   function Connect_Selection_Changed
     (H : List_Box_Handle; CB : Selection_Changed_Callback)
      return Selection_Changed_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Selection_Changed (List_Box_Widget (Ptr.all), CB);
      end if;
      return Selection_Changed_Signals.No_Connection;
   end Connect_Selection_Changed;

   procedure Disconnect_Selection_Changed
     (H : List_Box_Handle; Id : Selection_Changed_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Selection_Changed (List_Box_Widget (Ptr.all), Id);
      end if;
   end Disconnect_Selection_Changed;

end Adi.Widget.List_Box;
