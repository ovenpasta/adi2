--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Styles;  use Adi.CSS_Styles;
with Adi.Layout_Util; use Adi.Layout_Util;
with Adi.Log;

package body Adi.Widget.Stack is

   function Child_Participates (Child : Widget_Access) return Boolean is
   begin
      return Child /= null
        and then Has_Flag (Child.all, Visible)
        and then Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).Display
                   /= Display_None;
   end Child_Participates;

   ---------------------------------------------------------------------------
   --  Construction
   ---------------------------------------------------------------------------

   function Create_Handle return Stack_Handle is
      Result : constant Stack_Widget_Access := new Stack_Widget;
      P      : constant access Widget'Class := Result.all'Unchecked_Access;
   begin
      Result.Flags := [Visible => True, others => False];
      Register_Widget (Widget_Access (P));
      return (Id => Get_Handle (Result.all).Id);
   end Create_Handle;

   ----------------------
   -- Handle bridge --
   ----------------------

   function To_Widget_Handle (H : Stack_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_Stack (H : Widget_Handle) return Stack_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Stack_Widget'Class then
         return (Id => H.Id);
      end if;
      return Null_Stack_Handle;
   end Try_As_Stack;

   function Is_Valid (H : Stack_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : Stack_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles (H : Stack_Handle; Styles : Part_Style_Array) is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   ---------------------------------------------------------------------------
   --  Page Management
   ---------------------------------------------------------------------------

   --  The page added under Id while it is still alive and the child of
   --  W it was made then.
   function Page_At (W : Stack_Widget; Id : Page_Id) return Widget_Access is
      Page : constant Widget_Access :=
        Widget_Stores.Get (W.Pages (Id).Page.Id);
   begin
      if Page /= null and then Page.Attach_Gen = W.Pages (Id).Gen
        and then Get_Parent_Handle (Page.all) = Get_Handle (W)
      then
         return Page;
      end if;
      return null;
   end Page_At;

   procedure Emit_Changed (W : in out Stack_Widget; Id : Page_Id) is
      procedure Call (CB : Page_Changed_Callback) is begin CB (Id); end Call;
      procedure Emit is new Page_Changed_Signals.For_Each (Call);
   begin
      Emit (W.Changed);
   end Emit_Changed;

   procedure Set_Active (W : in out Stack_Widget; Id : Page_Id) is
      Old_Page : Widget_Access;
      New_Page : constant Widget_Access := Page_At (W, Id);
   begin
      if New_Page = null then
         return;
      end if;

      if Id = W.Active and then W.Has_Active then
         return;
      end if;

      if W.Has_Active then
         Old_Page := Page_At (W, W.Active);
         if Old_Page /= null then
            Set_Flag (Old_Page.all, Visible, False);
         end if;
      end if;

      W.Active := Id;
      W.Has_Active := True;
      Set_Flag (New_Page.all, Visible, True);
      Mark_Dirty (W);
      Emit_Changed (W, Id);
   end Set_Active;

   function Get_Active (W : Stack_Widget) return Page_Id is
   begin
      return W.Active;
   end Get_Active;

   function Get_Active_Widget (W : Stack_Widget) return Widget_Access is
   begin
      if W.Has_Active then
         return Page_At (W, W.Active);
      end if;
      return null;
   end Get_Active_Widget;

   function Get_Active_Widget_Handle (W : Stack_Widget) return Widget_Handle is
      Page : constant Widget_Access := Get_Active_Widget (W);
   begin
      if Page = null then
         return Null_Handle;
      end if;
      return Get_Handle (Page.all);
   end Get_Active_Widget_Handle;

   function Get_Page (W : Stack_Widget; Id : Page_Id) return Widget_Access
     renames Page_At;

   function Get_Page_Handle
     (W  : Stack_Widget;
      Id : Page_Id) return Widget_Handle
   is
      Page : constant Widget_Access := Get_Page (W, Id);
   begin
      if Page = null then
         return Null_Handle;
      end if;
      return Get_Handle (Page.all);
   end Get_Page_Handle;

   procedure Connect_Changed (W  : in out Stack_Widget;
                              CB : Page_Changed_Callback) is
   begin
      W.Changed.Connect (CB);
   end Connect_Changed;

   function Connect_Changed (W  : in out Stack_Widget;
                             CB : Page_Changed_Callback)
      return Page_Changed_Signals.Connection_Id is
   begin
      return W.Changed.Connect (CB);
   end Connect_Changed;

   procedure Disconnect_Changed
     (W : in out Stack_Widget; Id : Page_Changed_Signals.Connection_Id) is
   begin
      W.Changed.Disconnect (Id);
   end Disconnect_Changed;

   ---------------------------------------------------------------------------
   --  Measurement
   ---------------------------------------------------------------------------

   --  Pages overlap, so the stack is as tall at a given width as its
   --  tallest participating page is at that same width.
   overriding function Measure_Content_At_Width
     (W : Stack_Widget; Assigned_Width : Pixel_Type) return Size_2D
   is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      Padding : constant Edge_Pixels := Get_Padding_Px (Style);
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
      Content_W : constant Pixel_Type :=
        Assigned_Width - Padding.Left - Padding.Right
                       - Border.Left - Border.Right;
      Tallest : Pixel_Type := 0.0;
      Any : Boolean := False;
   begin
      if Content_W <= 0.0 then
         return Get_Preferred_Size (W);
      end if;

      for Child of W.Children loop
         if Child_Participates (Child) then
            Any := True;
            Tallest := Pixel_Type'Max
              (Tallest, Measure_At_Width (Child.all, Content_W).Height);
         end if;
      end loop;

      if not Any then
         return Get_Preferred_Size (W);
      end if;

      return (Width  => Assigned_Width,
              Height => Tallest + Padding.Top + Padding.Bottom
                                + Border.Top + Border.Bottom);
   end Measure_Content_At_Width;

   overriding function Measure_Content (W : Stack_Widget) return Size_2D is
      Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Padding : constant Edge_Pixels := Get_Padding_Px (Style);
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
      Result : Size_2D := (0.0, 0.0);
   begin
      for Child of W.Children loop
         if Child_Participates (Child) then
            declare
               Pref : constant Size_2D := Get_Preferred_Size (Child.all);
            begin
               Result.Width := Pixel_Type'Max (Result.Width, Pref.Width);
               Result.Height := Pixel_Type'Max (Result.Height, Pref.Height);
            end;
         end if;
      end loop;

      return Outer_Size (Result, Padding, Border);
   end Measure_Content;

   --  Minimum over the participating pages, taken as a max on both
   --  axes because pages overlap rather than stack. Child_Participates
   --  excludes hidden pages, so in practice this measures the active
   --  page, not the tallest registered one. Content_Min selects each
   --  page's content floor instead of what it demands.
   Stack_Scrolling_Warned : Boolean := False;

   procedure Warn_Unsupported_Stack_Scrolling is
   begin
      if Stack_Scrolling_Warned then
         return;
      end if;
      Stack_Scrolling_Warned := True;
      Adi.Log.Warning
        ("Adi.Widget.Stack: overflow scroll/auto on a stack is not "
         & "supported and leaves content unclickable. Put the overflow "
         & "on the page instead, which also gives each page its own "
         & "scroll offset. overflow:hidden on a stack is fine.");
   end Warn_Unsupported_Stack_Scrolling;

   function Aggregate_Page_Minimums
     (W              : Stack_Widget;
      Content_Min    : Boolean;
      Assigned_Width : Pixel_Type := Unknown_Assigned_Width) return Size_2D
   is
      Style  : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      --  Read before the dispatching calls below: a stored style does
      --  not stand across them.
      Over_X  : constant Overflow_Value := Style.Overflow_X;
      Over_Y  : constant Overflow_Value := Style.Overflow_Y;
      Padding : constant Edge_Pixels := Get_Padding_Px (Style);
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);
      --  Pages are stacked, so each one spans the stack's content width.
      Page_Width : constant Pixel_Type :=
        (if Assigned_Width = Unknown_Assigned_Width
         then Unknown_Assigned_Width
         else Pixel_Type'Max
                (0.0,
                 Content_Box
                   ((X => 0.0, Y => 0.0,
                     Width => Assigned_Width, Height => 0.0), Style).Width));
      Result : Size_2D := (0.0, 0.0);
   begin
      for Child of W.Children loop
         if Child_Participates (Child) then
            declare
               --  Same cap-and-floor rule Box applies to its children.
               Min : constant Size_2D :=
                 (if not Content_Min then Get_Min_Size (Child.all)
                  elsif Page_Width = Unknown_Assigned_Width
                    then Effective_Min_Size (Child.all)
                  else Effective_Min_Size_At_Width (Child.all, Page_Width));
            begin
               Result.Width := Pixel_Type'Max (Result.Width, Min.Width);
               Result.Height := Pixel_Type'Max (Result.Height, Min.Height);
            end;
         end if;
      end loop;

      --  Like Box: an axis that hides or scrolls its overflow absorbs
      --  its pages' minimum rather than propagating it upward.
      --  Only clipping is sound here; Layout diagnoses the scrolling
      --  case, which it sees on every frame.
      --
      if Is_Scroll_Container (Over_Y) then
         Result.Height := 0.0;
      end if;
      if Is_Scroll_Container (Over_X) then
         Result.Width := 0.0;
      end if;

      return Outer_Size (Result, Padding, Border);
   end Aggregate_Page_Minimums;

   overriding function Get_Min_Size (W : Stack_Widget) return Size_2D is
      CSS_Min : constant Size_2D := Get_Min_Size (Widget (W));
      Result  : constant Size_2D :=
        Aggregate_Page_Minimums (W, Content_Min => False);
   begin
      return
        (Width  => Pixel_Type'Max (CSS_Min.Width, Result.Width),
         Height => Pixel_Type'Max (CSS_Min.Height, Result.Height));
   end Get_Min_Size;

   overriding function Get_Content_Min_Size (W : Stack_Widget) return Size_2D
   is
   begin
      return Aggregate_Page_Minimums (W, Content_Min => True);
   end Get_Content_Min_Size;

   overriding function Get_Content_Min_Size_At_Width
     (W : Stack_Widget; Assigned_Width : Pixel_Type) return Size_2D
   is
   begin
      return Aggregate_Page_Minimums
        (W, Content_Min => True, Assigned_Width => Assigned_Width);
   end Get_Content_Min_Size_At_Width;

   ---------------------------------------------------------------------------
   --  Build_Items
   ---------------------------------------------------------------------------

   overriding procedure Build_Items (W : in out Stack_Widget) is
   begin
      if Item_Count (W) = 0 then
         Add_Item (W, Make_Panel (Main_Part, W.Geometry, 0));
      end if;

      W.Items.Reference (Panel_Idx).Geometry := W.Geometry;
   end Build_Items;

   overriding procedure Layout (W : in out Stack_Widget) is
      Style   : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (W, Main_Part)).all;
      Pad     : constant Edge_Pixels := Get_Padding_Px (Style);
      Border  : constant Edge_Pixels := Get_Border_Width_Px (Style);

      Content_X : constant Pixel_Type :=
         W.Geometry.X + Pad.Left + Border.Left;
      Content_Y : constant Pixel_Type :=
         W.Geometry.Y + Pad.Top + Border.Top;
      Content_W : constant Pixel_Type :=
         W.Geometry.Width - Pad.Left - Pad.Right - Border.Left - Border.Right;
      Content_H : constant Pixel_Type :=
         W.Geometry.Height - Pad.Top - Pad.Bottom - Border.Top - Border.Bottom;

      Child_Geom : constant Rectangle :=
         (X => Content_X, Y => Content_Y,
          Width => Content_W, Height => Content_H);
   begin
      --  Scrolling a Stack directly is not supported: every page gets the
      --  stack's content box, so a page taller or wider than the viewport
      --  keeps content that is drawn and scrolled yet sits outside the
      --  page's own geometry, where hit testing will not reach it. Put the
      --  overflow on the page instead — it then owns the viewport, and
      --  each page keeps its own scroll offset.
      if Overflow_Is_Scrollable (Style.Overflow_Y)
        or else Overflow_Is_Scrollable (Style.Overflow_X)
      then
         Warn_Unsupported_Stack_Scrolling;
      end if;

      --  Only the active page shows.
      declare
         Shown : constant Widget_Access :=
           (if W.Has_Active then Page_At (W, W.Active) else null);
      begin
         for Child of W.Children loop
            if Child /= Shown then
               Set_Flag (Child.all, Visible, False);
            end if;
         end loop;
      end;

      for I in 1 .. Child_Count (W) loop
         declare
            Child_H : constant Widget_Handle := Get_Child_Handle (W, I);
            Child   : constant Widget_Access := Widget_Stores.Get (Child_H.Id);
         begin
            if Child /= null
              and then Has_Flag (Child.all, Visible)
              and then Ref (Get_Resolved_Part_Handle (Child.all, Main_Part)).Display
                         /= Display_None
            then
               Set_Geometry (Child.all, Child_Geom);
               Layout_Child (Child.all);
            end if;
         end;
      end loop;
   end Layout;

   ---------------------------------------------------------------------------
   --  Handle methods
   ---------------------------------------------------------------------------

   --  Borrows: making a page shown emits Page_Changed.
   procedure Add_Page (H : Stack_Handle; Id : Page_Id; Page : Widget_Handle) is
      Ptr      : constant Widget_Access := Widget_Stores.Get (H.Id);
      Page_Ptr : constant Widget_Access := Widget_Stores.Get (Page.Id);
   begin
      if Ptr /= null and then Page_Ptr /= null then
         declare
            Pin   : constant Widget_Ref := Borrow (To_Widget_Handle (H));
            SW    : Stack_Widget renames Stack_Widget (Pin.Ptr.all);
            Shown : constant Widget_Access :=
              (if SW.Has_Active then Page_At (SW, SW.Active) else null);
            Was   : constant Page_Id := SW.Active;
            Old   : constant Widget_Access := Page_At (SW, Id);
         begin
            Add_Child (SW, Page);

            --  One id per page: the page leaves any other it had.
            for Other in Page_Id loop
               if Other /= Id and then SW.Pages (Other).Page = Page then
                  SW.Pages (Other) := (Null_Handle, 0);
               end if;
            end loop;
            SW.Pages (Id) := (Page, Page_Ptr.Attach_Gen);

            --  A page replaced under its id stays a child, hidden.
            if Old /= null and then Old /= Page_Ptr then
               Set_Flag (Old.all, Visible, False);
            end if;

            --  The page shown stays shown, under its new id; with none
            --  shown, or the shown one replaced, this one is.
            if Shown = null or else Shown = Page_Ptr or else Shown = Old then
               SW.Active := Id;
               SW.Has_Active := True;
               Set_Flag (Page_Ptr.all, Visible, True);
               if Shown /= Page_Ptr or else Was /= Id then
                  Emit_Changed (SW, Id);
               end if;
            else
               Set_Flag (Page_Ptr.all, Visible, False);
            end if;
         end;
      end if;
   end Add_Page;

   --  Set_Active emits Page_Changed, so it borrows: a subscriber may
   --  destroy the stack.
   procedure Set_Active (H : Stack_Handle; Id : Page_Id) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         declare
            Pin : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_Active (Stack_Widget (Pin.Ptr.all), Id);
         end;
      end if;
   end Set_Active;

   function Get_Active (H : Stack_Handle) return Page_Id is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Active (Stack_Widget (Ptr.all));
      end if;
      return Page_Id'First;
   end Get_Active;

   function Get_Active_Widget_Handle (H : Stack_Handle) return Widget_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Active_Widget_Handle (Stack_Widget (Ptr.all));
      end if;
      return Null_Handle;
   end Get_Active_Widget_Handle;

   function Get_Page_Handle
     (H  : Stack_Handle;
      Id : Page_Id) return Widget_Handle
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Page_Handle (Stack_Widget (Ptr.all), Id);
      end if;
      return Null_Handle;
   end Get_Page_Handle;

   procedure Connect_Changed
     (H : Stack_Handle; CB : Page_Changed_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Changed (Stack_Widget (Ptr.all), CB);
      end if;
   end Connect_Changed;

   function Connect_Changed
     (H : Stack_Handle; CB : Page_Changed_Callback)
      return Page_Changed_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Changed (Stack_Widget (Ptr.all), CB);
      end if;
      return Page_Changed_Signals.No_Connection;
   end Connect_Changed;

   procedure Disconnect_Changed
     (H : Stack_Handle; Id : Page_Changed_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Changed (Stack_Widget (Ptr.all), Id);
      end if;
   end Disconnect_Changed;

end Adi.Widget.Stack;
