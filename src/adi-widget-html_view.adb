--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings;
with Adi.Bidi;
with Adi.Clock;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.CSS_Imports;
with Adi.Log;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.SDL.TTF;           use Adi.SDL.TTF;

with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Images;      use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Layout_Blocks; use Adi.Widget.Html_View.Layout_Blocks;
with Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Parser;      use Adi.Widget.Html_View.Parser;
with Adi.Widget.Html_View.Sheets;      use Adi.Widget.Html_View.Sheets;

package body Adi.Widget.Html_View is

   --  The link fragment under (X, Y), or 0.
   --  A link under it wins over a summary's box, which may be laid out
   --  after the links inside it.
   function Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      Summary : Natural := 0;
   begin
      --  Last first: what was laid out later is drawn on top.
      for I in reverse 1 .. Natural (Self.Links.Length) loop
         declare
            G : constant Rectangle := Self.Links.Element (Positive (I)).Geometry;
         begin
            if Has_Visible_Area (G)
              and then X >= G.X and then X <= G.X + G.Width
              and then Y >= G.Y and then Y <= G.Y + G.Height
            then
               if Length (Self.Links.Element (Positive (I)).Href) > 0 then
                  return I;
               elsif Summary = 0 then
                  Summary := I;
               end if;
            end if;
         end;
      end loop;

      return Summary;
   end Link_At;

   function Find_Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return String
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then "" else To_String (Self.Links (I).Href));
   end Find_Link_At;

   --  The a element under (X, Y), or 0.
   function Link_Node_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      I : constant Natural := Link_At (Self, X, Y);
   begin
      return (if I = 0 then 0 else Self.Links (I).Node);
   end Link_Node_At;

   --  The canvas background html's own rules give, as rules.
   function Html_Background_Slots (Self : Html_View) return Rule_Slots is
   begin
      return L : Rule_Slots do
         if Opt_Bg_Color.Is_Set (Self.Html_Background) then
            Apply_Property (L, Prop_Background_Color, Intern (Self.Html_Background.Value));
         elsif Opt_Bg_Color.Is_None (Self.Html_Background) then
            Clear_Property (L, Prop_Background_Color);
         end if;
         if Opt_Bg_Image.Is_Set (Self.Html_Background_Image) then
            Apply_Property (L, Prop_Background_Image, Intern (Self.Html_Background_Image.Value));
         elsif Opt_Bg_Image.Is_None (Self.Html_Background_Image) then
            Clear_Property (L, Prop_Background_Image);
         end if;
      end return;
   end Html_Background_Slots;

   procedure Layout_Document
     (Self : in out Html_View; Result : out Document_Layout) is
      Main_Style       : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  The locals below, on the heap; renamed where they were declared.
      Holder : Context_Holder;
      C      : Layout_Context renames Holder.Context.all;
      --  What the document inherits from the widget: a copy, held in the
      --  context, since layout reads it past calls a stored value does
      --  not stand across. The widget's own opacity and visibility are
      --  its own, drawn by its renderer, and not the page's to inherit.
      Text_Part_Style : Resolved_Style renames C.Text_Part_Style;
      Content          : Rectangle renames C.Content;
      Root_Font_Px     : Pixel_Type renames C.Root_Font_Px;

      Document_Rules   : Rule_Slots renames C.Document_Rules;
      Document_Style   : Resolved_Style renames C.Document_Style;
      --  The item painting body's background over the canvas, or 0.
      Canvas_Index     : Natural renames C.Canvas_Index;
      --  The body element whose background the canvas took, or 0: its
      --  own box paints none.
      Canvas_Body      : Natural renames C.Canvas_Body;
      Flow_Items       : Natural renames C.Flow_Items;

      Flow : Flow_State renames C.Flow;

      --  Panels of elements with a mask-image, each followed by the
      --  item its mask is drawn in, filled once the layout is final.
      Masked : Node_Index_Vectors.Vector renames C.Masked;

      --  Bidi: the document may hold what needs reordering.
      Bidi_Gate   : Boolean renames C.Bidi_Gate;

      Y : Pixel_Type renames Flow.Y;
      Line_Base_H       : Pixel_Type renames Flow.Line_Base_H;
      Line_Base_Ascent  : Pixel_Type renames Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames Flow.Line_Base_Descent;
      Current_Line_H       : Pixel_Type renames Flow.Current_Line_H;
      Current_Line_Ascent  : Pixel_Type renames Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames Flow.Current_Line_Descent;
      Current_Line_Align   : Text_Align_Value renames Flow.Current_Line_Align;
      Current_Line_RTL     : Boolean renames Flow.Current_Line_RTL;

   begin
      C.View := Self'Unchecked_Access;
      C.Result := Result'Unrestricted_Access;
      Text_Part_Style :=
        (Ref (Get_Resolved_Part_Handle (Self, Text_Part)).all
         with delta Opacity => Opacity_Opaque, Visibility => Visibility_Visible);
      Content := Content_Box (Self.Geometry, Main_Style);
      Root_Font_Px :=
        Pixel_Type'Max
          (1.0,
           Html_Root_Font_Size_Px
             (Self.Root_Font_Size,
              Self.Content_Scale,
              Content.Width,
              Content.Height));
      Document_Rules := Tag_Default_Slots ("body");
      Flow.Block_Right := Content.Width;
      Bidi_Gate := Bidi_Possible (Self);

      Self.Stats.Bidi_Blocks := 0;
      Self.Stats.Bidi_Unordered := 0;
      Self.Stats.Bidi_Undrawn := 0;
      Self.Stats.Layout_Work := 0;
      Self.Stats.Work_Cut := False;
      Self.Stats.Float_Steps := 0;
      Self.Float_Steps := 0;
      C.Work_Limit := Layout_Items.Work_Limit (Self);
      Result.Items.Clear;
      Result.Links.Clear;
      --  A placeholder so every index below lines up; emission gives it
      --  the widget's own box, which is not part of the document.
      Result.Items.Append
        (Make_Panel (Main_Part, (0.0, 0.0, 0.0, 0.0), 0));

      if not Has_Visible_Area (Content) then
         return;
      end if;

      if not Self.Nodes.Is_Empty then
         Document_Rules := Element_Cascade_Rules (Self, 1);
      end if;

      Document_Style := Resolve_Element_Style (Document_Rules, Text_Part_Style, True);
      Cascade_Font_Size (C, Document_Style, Text_Part_Style);

      --  What the root's percentage height is of. The initial containing
      --  block has the view's size and is definite (CSS 2.1 10.1); html,
      --  in it, is definite when its height is. html and body are one box
      --  here: one whose height only html gives has html's, of the
      --  initial containing block; one body gives a height to has it of
      --  html's (10.5).
      if not Self.Body_Sets_Height then
         C.Block_Def_H := Content.Height;
      elsif Opt_Size.Is_Set (Self.Html_Height)
        and then Opt_Size.Resolve (Self.Html_Height).Kind = Fixed
      then
         C.Block_Def_H := Pixel_Type'Max
           (0.0,
            Local_Length_To_Px
              (C, Opt_Size.Resolve (Self.Html_Height).Size, Content.Height, Root_Font_Px));
      end if;

      declare
         Line : constant Line_Metrics := Line_Of (C, Document_Style);
      begin
         Line_Base_H := Pixel_Type'Max (1.0, Line.Height);
         Line_Base_Ascent := Pixel_Type'Max (1.0, Line.Ascent);
         Line_Base_Descent := Pixel_Type'Max (0.0, Line.Descent);
      end;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      Current_Line_Align := Document_Style.Text_Align;
      Current_Line_RTL := Document_Style.Direction = Dir_RTL;

      if Natural (Self.Nodes.Length) > 0 then
         --  The canvas, behind everything, takes html's background; else
         --  the body element's, which then paints none of its own. Without
         --  a body element, the root (html and body rules) is the body.
         declare
            function Painted (S : Resolved_Style) return Boolean is
              (S.Background_Color /= Default_Background
               or else S.Background_Image /= Default_Background_Image);
            From : Resolved_Style := Document_Style;
         begin
            if Self.Body_Element /= 0 then
               if Opt_Bg_Color.Is_Set (Self.Html_Background)
                 or else Opt_Bg_Image.Is_Set (Self.Html_Background_Image)
               then
                  declare
                     Html : constant Resolved_Style :=
                       Resolve_Element_Style (Html_Background_Slots (Self), Text_Part_Style, True);
                  begin
                     From.Background_Color := Used_Color (Html.Background_Color, Html.Color);
                     From.Background_Image := Html.Background_Image;
                  end;
               else
                  Ensure_Cascade (Self, Self.Body_Element);
                  declare
                     Body_Style : constant Resolved_Style :=
                       Resolve_Element_Style (Self, Self.Body_Element, Document_Style, True);
                  begin
                     From.Background_Color :=
                       Used_Color (Body_Style.Background_Color, Body_Style.Color);
                     From.Background_Image := Body_Style.Background_Image;
                     if Painted (Body_Style) then
                        Canvas_Body := Self.Body_Element;
                     end if;
                  end;
               end if;
            end if;
            if Painted (From) then
               declare
                  Canvas : Resolved_Style;
                  It     : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
               begin
                  Canvas.Background_Color := From.Background_Color;
                  Canvas.Background_Image := From.Background_Image;
                  Canvas.Opacity := From.Opacity;
                  Canvas.Visibility := From.Visibility;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern_Used (Canvas);
                  Result.Items.Append (It);
                  Canvas_Index := Natural (Result.Items.Last_Index);
               end;
            end if;
         end;

         if Self.Nodes (1).Kind = Element_Node then
            Layout_Node (C, 1, Text_Part_Style, "");
         end if;
      end if;

      Flush_Pending_Margin (C);
      Finalize_Line (C);

      --  The flow's own items: absolutes scroll, but do not size the
      --  document for a container that measures it.
      Flow_Items := Natural (Result.Items.Length);
      Lay_Out_Absolutes (C);
      Apply_Shifts (C);
      for Panel of Masked loop
         Fill_Mask (C, Panel);
      end loop;
      Apply_Clips (C);

      declare
         Content_End_Y : Pixel_Type :=
           (if Has_Line_Content (C) then Y + Current_Line_H else Y);
         Flow_End_Y    : Pixel_Type := Content_End_Y;
      begin
         for I in 2 .. Natural (Result.Items.Length) loop
            declare
               It : constant Item := Result.Items.Element (I);
               --  What a box clips does not reach past it (CSS Overflow
               --  3, 2.2): it adds to no scrollable overflow outside.
               Bottom : constant Pixel_Type :=
                 (if It.Has_Clip
                  then Pixel_Type'Min
                         (It.Geometry.Y + It.Geometry.Height, It.Clip.Y + It.Clip.Height)
                  else It.Geometry.Y + It.Geometry.Height);
            begin
               if Bottom > Content_End_Y then
                  Content_End_Y := Bottom;
               end if;
               if I <= Flow_Items and then Bottom > Flow_End_Y then
                  Flow_End_Y := Bottom;
               end if;
            end;
         end loop;

         Result.Scroll_H :=
           Pixel_Type'Max (Content.Height, Content_End_Y);
         if Canvas_Index > 0 then
            Result.Items.Reference (Canvas_Index).Geometry :=
              (0.0, 0.0, Content.Width, Result.Scroll_H);
         end if;

         --  Track the document's intrinsic size so Measure_Content can
         --  return it.  Cached_Content_H is the real (un-clamped) bottom
         --  of the last block — what the parent flex should size to,
         --  not the max(viewport, content) value that Scroll_Content_H
         --  holds for scrollbar math.
         Result.Content_W := Content.Width;
         Result.Content_H := Pixel_Type'Max (0.0, Flow_End_Y);
      end;

      --  Reordered once what the flow reaches is measured: absolutes
      --  then paint among it.
      Order_Paint (C);

      Result.Viewport_H := Content.Height;
      --  Reached only when the widget had somewhere to lay out. An early
      --  return leaves the previous metrics standing, as before.
      Result.Sized := True;
      Self.Stats.Float_Steps :=
        (if Self.Stats.Float_Steps <= Natural'Last - Self.Float_Steps
         then Self.Stats.Float_Steps + Self.Float_Steps else Natural'Last);
      Self.Float_Steps := 0;
   end Layout_Document;
   procedure Emit_Items (Self : in out Html_View; L : Document_Layout) is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      Content : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      Origin_X : constant Pixel_Type := Content.X;
      Origin_Y : constant Pixel_Type := Content.Y - Get_Scroll_Offset_Y (Self);

      function Placed (R : Rectangle) return Rectangle is
        ((X => R.X + Origin_X, Y => R.Y + Origin_Y,
          Width => R.Width, Height => R.Height));

      --  A link scrolled out of the viewport must not answer a click
      --  inside it, so the clip is applied where the viewport is known.
      function Clipped (R : Rectangle) return Rectangle is
         X1 : constant Pixel_Type := Pixel_Type'Max (R.X, Content.X);
         Y1 : constant Pixel_Type := Pixel_Type'Max (R.Y, Content.Y);
         X2 : constant Pixel_Type :=
           Pixel_Type'Min (R.X + R.Width, Content.X + Content.Width);
         Y2 : constant Pixel_Type :=
           Pixel_Type'Min (R.Y + R.Height, Content.Y + Content.Height);
      begin
         return (X => X1, Y => Y1,
                 Width  => Pixel_Type'Max (0.0, X2 - X1),
                 Height => Pixel_Type'Max (0.0, Y2 - Y1));
      end Clipped;

      --  A band above and below the viewport. It covers what paints
      --  outside a rectangle in ways this cannot measure -- an
      --  antialiased fringe, a glyph that overhangs its line box -- and
      --  keeps the emitted set from churning at the exact boundary
      --  while a scroll is under way.
      Overscan : constant Pixel_Type :=
        Pixel_Type'Max (64.0, Content.Height / 2.0);

      Band : constant Rectangle :=
        (X      => Content.X,
         Y      => Content.Y - Overscan,
         Width  => Content.Width,
         Height => Content.Height + 2.0 * Overscan);

      --  What an item can actually paint over. The same helper the
      --  renderer's expansion is derived from, so an item is never
      --  dropped while its shadow still reaches the viewport.
      function Paint_Bounds (It : Item; R : Rectangle) return Rectangle is
        (if It.Has_Style_Override
         then Item_Paint_Bounds (Ref (It.Style_Override).all, R)
         else Item_Paint_Bounds
                (Ref (Get_Resolved_Part_Handle (Self, It.Part)).all, R));

      function Overlaps_Band (R : Rectangle) return Boolean is
        (R.Y + R.Height >= Band.Y and then R.Y <= Band.Y + Band.Height);

      First : Boolean := True;
   begin
      Clear_Items (Self);
      for It of L.Items loop
         declare
            Placed_Item : Item := It;
         begin
            --  The main panel is the widget's own box, not part of the
            --  document that scrolls inside it, and it is always drawn.
            if First then
               Placed_Item.Geometry := Self.Geometry;
               First := False;
               Add_Item (Self, Placed_Item);
            else
               Placed_Item.Geometry := Placed (It.Geometry);
               if It.Has_Clip then
                  Placed_Item.Clip := Placed (It.Clip);
               end if;
               --  Only what the viewport can show is emitted. The
               --  document's size and scroll extent come from the whole
               --  layout, so what is left out costs nothing but the
               --  copy. Order and z-order survive because this walks
               --  the layout in order and only skips. What an unseen
               --  element holds is left out too.
               if not (It.Has_Style_Override
                       and then Is_Unseen (Ref (It.Style_Override).all))
                 and then Overlaps_Band (Paint_Bounds (It, Placed_Item.Geometry))
               then
                  Add_Item (Self, Placed_Item);
               end if;
            end if;
         end;
      end loop;

      --  Hit testing cannot reach outside the viewport either, so the
      --  same band decides which links are worth keeping.
      Self.Links.Clear;
      for Frag of L.Links loop
         declare
            Placed_Frag : constant Rectangle := Placed (Frag.Geometry);
         begin
            if not Frag.Hidden and then Overlaps_Band (Placed_Frag) then
               Self.Links.Append
                 (Link_Fragment'(Geometry => Clipped (Placed_Frag),
                                 Href     => Frag.Href,
                                 Node     => Frag.Node,
                                 Hidden   => False));
            end if;
         end;
      end loop;

      if L.Sized then
         Self.Scroll_Content_H  := L.Scroll_H;
         Self.Cached_Content_W  := L.Content_W;
         Self.Cached_Content_H  := L.Content_H;
         Self.Scroll_Viewport_H := L.Viewport_H;
         Update_Scrollbar_Geometry (Self);
      end if;
   end Emit_Items;

   function Current_Key (Self : Html_View) return Cache_Key is
      Main_Style : constant Resolved_Handle :=
        Get_Resolved_Part_Handle (Self, Main_Part);
      Content : constant Rectangle :=
        Content_Box (Self.Geometry, Ref (Main_Style).all);
   begin
      return
        (Valid      => True,
         Doc_Gen    => Self.Doc_Generation,
         Font_Gen   => Adi.Font.Environment_Generation,
         Store_Gen  => Adi.Resolved_Styles.Generation,
         Content_W  => Content.Width,
         Content_H  => Content.Height,
         DIP_Scale  => Get_Active_DIP_Scale,
         UI_Scale   => Get_Active_UI_Scale,
         Text_Scale => Get_Active_Text_Scale,
         HTML_Scale => Self.Content_Scale,
         Px_To_Dip  => Get_Px_Maps_To_Dip,
         Root_Font  => Self.Root_Font_Size,
         Main_Style => Main_Style,
         Text_Style => Get_Resolved_Part_Handle (Self, Text_Part),
         --  A pointer that has left the view hovers nothing in it.
         Hover_Node  =>
           (if Self.Dynamic_Rules and then Get_States (Self) (State_Hovered)
            then Self.Hovered_Node else 0),
         Active_Node => (if Self.Dynamic_Rules then Self.Active_Node else 0));
   end Current_Key;

   --  The buffer must never have been rendered: rendering fills the
   --  TTF and font caches on the items it draws, and those belong to
   --  the copies in Self.Items, not to a layout that outlives them.
   function Unrendered (L : Document_Layout) return Boolean is
      use type Adi.SDL.TTF.TextEngine.TTF_Text_Access;
   begin
      return (for all It of L.Items =>
                It.Cached_TTF_Text = null and then It.Cached_Font = null);
   end Unrendered;

   --  The sheet again for a viewport whose media queries answer
   --  otherwise than the one it was loaded for.
   procedure Follow_Media (Self : in out Html_View) is
   begin
      if Adi.CSS_Media.Answers (Self.Media_Queries, Media_Viewport (Self))
           /= To_String (Self.Media_Answers)
      then
         Load_Combined_CSS (Self, To_String (Self.Document_CSS));
      end if;
   end Follow_Media;

   --  What of the measurements kept still holds for a layout of Key:
   --  none once anything a measurement reads has changed (the document,
   --  its styles, fonts, size, scale, what is hovered or pressed); else
   --  all but those of generated nodes, made again by each layout, those
   --  holding an image that has loaded since, and those that took one
   --  that went.
   procedure Keep_Trials (Self : in out Html_View; Key : Cache_Key) is
      Last_Node : constant Natural := Natural (Self.Nodes.Length);
      Env       : Cache_Key := Key;

      package Loaded_Maps is new Ada.Containers.Indefinite_Hashed_Maps
        (Key_Type => String, Element_Type => Boolean,
         Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
      --  Each image asked about once.
      Asked : Loaded_Maps.Map;

      function Loaded (Src : Unbounded_String) return Boolean is
         S : constant String := To_String (Src);
         C : constant Loaded_Maps.Cursor := Asked.Find (S);
      begin
         if Loaded_Maps.Has_Element (C) then
            return Loaded_Maps.Element (C);
         end if;
         declare
            Now : constant Boolean := Adi.Image.Is_Valid (Resolve_Image (Self, S));
         begin
            Asked.Insert (S, Now);
            return Now;
         end;
      end Loaded;
   begin
      Env.Valid := True;
      if not Self.Trials_Key.Valid or else Self.Trials_Key /= Env then
         Self.Trials.Clear;
         Self.Trials_Key := Env;
         return;
      end if;
      declare
         Position : Trial_Maps.Cursor := Self.Trials.First;
         Next     : Trial_Maps.Cursor;
         Dropped  : Boolean := True;
      begin
         while Trial_Maps.Has_Element (Position) loop
            Next := Trial_Maps.Next (Position);
            if Trial_Maps.Key (Position).Node > Last_Node
              or else (for some Src of Self.Trials.Constant_Reference (Position).Unloaded =>
                         Loaded (Src))
            then
               Self.Trials.Delete (Position);
            end if;
            Position := Next;
         end loop;
         --  Then those that took one gone, until none more go. A
         --  measurement takes those of nodes inside its own, which come
         --  later: from the last, one pass mostly does.
         while Dropped loop
            Dropped := False;
            Position := Self.Trials.Last;
            while Trial_Maps.Has_Element (Position) loop
               Next := Trial_Maps.Previous (Position);
               if (for some Key of Self.Trials.Constant_Reference (Position).Uses =>
                     not Self.Trials.Contains (Key))
               then
                  Self.Trials.Delete (Position);
                  Dropped := True;
               end if;
               Position := Next;
            end loop;
         end loop;
      end;
   end Keep_Trials;

   procedure Layout_And_Build (Self : in out Html_View) is
   begin
      Follow_Media (Self);
      declare
         Key : constant Cache_Key := Current_Key (Self);
      begin
      if not Self.Layout_Key.Valid or else Self.Layout_Key /= Key then
         Self.Layout_Passes := Self.Layout_Passes + 1;
         --  Generated nodes go only with the cascade they came from.
         Follow_Pointer (Self);
         if not Self.Generated_Current then
            Drop_Generated (Self);
            Self.Generated_Current := True;
         end if;
         Keep_Trials (Self, Key);
         Self.Stats.Cascade_Time := 0.0;
         Self.Stats.Cascades := 0;
         Self.Stats.Trials := 0;
         declare
            Started  : constant Adi.Clock.Time := Adi.Clock.Now;
            Measures : constant Natural := Text_Measures;
            Spent    : constant Duration := Text_Time;
         begin
            declare
               Gate : constant Boolean := Bidi_Possible (Self);
            begin
               Layout_Document (Self, Self.Layout_Cache);
               --  The layout met what needs bidi reordering only as it
               --  went, a style with direction: rtl or generated text: once
               --  more with every block read for it.
               if Bidi_Possible (Self) /= Gate then
                  Self.Trials.Clear;
                  Layout_Document (Self, Self.Layout_Cache);
               end if;
            end;
            --  Once a measurement was cut short for want of work, none
            --  made in the layout is kept.
            if Self.Stats.Work_Cut then
               Self.Trials.Clear;
            end if;
            --  The measurements hold for what the layout left: fonts it
            --  loaded were loaded before anything measured with them.
            Self.Trials_Key := Current_Key (Self);
            Self.Stats.Layout_Time := Since (Started);
            Self.Stats.Text_Measures := Text_Measures - Measures;
            Self.Stats.Text_Time := Text_Time - Spent;
         end;
         Self.Stats.Layouts := Self.Stats.Layouts + 1;
         Self.Layout_Key := Key;
         pragma Assert (Unrendered (Self.Layout_Cache),
                        "a rendered layout must not be cached");
      end if;

      pragma Assert (Unrendered (Self.Layout_Cache),
                     "the cached layout must still be unrendered");
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Emit_Items (Self, Self.Layout_Cache);
         Self.Stats.Emit_Time := Since (Started);
      end;
      end;
   end Layout_And_Build;

   function Create return Html_View_Access is
      Result : constant Html_View_Access := new Html_View;
   begin
      Set_Flag (Result.all, Visible, True);
      Set_Flag (Result.all, Clickable, True);
      --  No styles of its own: a fresh view brings neither appearance
      --  nor layout behaviour. Scrolling is opt-in, like any other
      --  widget -- declare overflow-y: auto to make it a viewport, or
      --  leave it visible to size the widget to its document.
      Register_Widget (Widget_Access (Result));
      return Result;
   end Create;

   -------------------
   -- Create_Handle --
   -------------------

   function Create_Handle return Html_View_Handle is
   begin
      return (Id => Get_Handle (Create.all).Id);
   end Create_Handle;

   ----------------------
   -- Handle bridge --
   ----------------------

   function To_Widget_Handle (H : Html_View_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_Html_View (H : Widget_Handle) return Html_View_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Html_View'Class then
         return (Id => H.Id);
      end if;
      return Null_Html_View_Handle;
   end Try_As_Html_View;

   function Is_Valid (H : Html_View_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : Html_View_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles
     (H : Html_View_Handle; Styles : Part_Style_Array) is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   --------------------
   -- Handle methods --
   --------------------

   procedure Assets_Changed (Self : in out Html_View) is
   begin
      Self.Layout_Key.Valid := False;
      --  An image that arrives may change the document's height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Assets_Changed;

   procedure Assets_Changed (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Assets_Changed (Html_View (Ptr.all));
      end if;
   end Assets_Changed;

   procedure Set_HTML (H : Html_View_Handle; Source : String) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_HTML (Html_View (Ptr.all), Source);
      end if;
   end Set_HTML;

   function Get_HTML (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_HTML (Html_View (Ptr.all));
      end if;
      return "";
   end Get_HTML;

   procedure Clear (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Clear (Html_View (Ptr.all));
      end if;
   end Clear;

   procedure Set_Content_Scale (H : Html_View_Handle; Scale : Pixel_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Content_Scale (Html_View (Ptr.all), Scale);
      end if;
   end Set_Content_Scale;

   function Get_Content_Scale (H : Html_View_Handle) return Pixel_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Content_Scale (Html_View (Ptr.all));
      end if;
      return 1.0;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
   end Connect_Link_Click;

   function Connect_Link_Click
     (H : Html_View_Handle; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Link_Click (Html_View (Ptr.all), CB);
      end if;
      return Link_Click_Signals.No_Connection;
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (H : Html_View_Handle; Id : Link_Click_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Link_Click (Html_View (Ptr.all), Id);
      end if;
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (H : Html_View_Handle; Callback : Asset_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Asset (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (H : Html_View_Handle; Callback : Resource_Load_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Resource (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Resource;

   procedure Set_Default_Stylesheet
     (H : Html_View_Handle; Path : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet (Html_View (Ptr.all), Path);
      end if;
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (H : Html_View_Handle; CSS : String)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Default_Stylesheet_String (Html_View (Ptr.all), CSS);
      end if;
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Default_Stylesheet (Html_View (Ptr.all));
      end if;
      return "";
   end Get_Default_Stylesheet;

   procedure Set_HTML
     (Self   : in out Html_View;
      Source : String)
   is
   begin
      Self.Source := To_Unbounded_String (Source);
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Adi.CSS_Styles.Rule_Pools.Clear (Self.Inline_Slots);
      Set_Scroll_Offset_Y (Self, 0.0);
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Parse_HTML (Self, Source);
         --  Parse_HTML ends by loading the style, timed apart.
         Self.Stats.Parse_Time :=
           Duration'Max (0.0, Since (Started) - Self.Stats.Style_Time);
         Self.Stats.Nodes := Natural (Self.Nodes.Length);
      end;
      --  Invalidate measure cache so next layout pass re-measures the
      --  document — the new source may be a different height.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Set_HTML;

   function Get_HTML (Self : Html_View) return String is
   begin
      return To_String (Self.Source);
   end Get_HTML;

   function Get_Document_Mode (Self : Html_View) return Document_Mode is (Self.Mode);

   function Get_Document_Mode (H : Html_View_Handle) return Document_Mode is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then No_Quirks else Html_View (Ptr.all).Mode);
   end Get_Document_Mode;

   procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean) is
   begin
      if Self.Quirks_Detection = Detect then
         return;
      end if;
      Self.Quirks_Detection := Detect;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (Self : Html_View) return Boolean is (Self.Quirks_Detection);

   function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh is (Self.Refresh);

   function Get_Refresh (H : Html_View_Handle) return Adi.HTML_Refresh.Refresh is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Adi.HTML_Refresh.No_Refresh else Html_View (Ptr.all).Refresh);
   end Get_Refresh;

   procedure Set_Quirks_Detection (H : Html_View_Handle; Detect : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Quirks_Detection (Html_View (Ptr.all), Detect);
      end if;
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (H : Html_View_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Ptr /= null and then Html_View (Ptr.all).Quirks_Detection;
   end Get_Quirks_Detection;

   function Statistics (Self : Html_View) return Html_Statistics is (Self.Stats);

   function Statistics (H : Html_View_Handle) return Html_Statistics is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then (others => <>) else Html_View (Ptr.all).Stats);
   end Statistics;

   procedure Clear (Self : in out Html_View) is
   begin
      Self.Source := Null_Unbounded_String;
      Self.Nodes.Clear;
      Self.Pseudo_Nodes.Clear;
      Self.Details.Clear;
      Self.Pressed_Summary := 0;
      Self.Mode := No_Quirks;
      Self.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Body_Element := 0;
      Self.Link_Color := Opt_Text_Color.Unset;
      Self.Table_Hints.Clear;
      Self.Directions.Clear;
      Self.Bidi_Text := False;
      Self.Bidi_Dir := False;
      Self.Bidi_RTL_Seen := False;
      Self.Links.Clear;
      Drop_Image_Cache (Self);
      Self.Inline_Style_Cache.Clear;
      Adi.CSS_Styles.Rule_Pools.Clear (Self.Inline_Slots);
      Load_Combined_CSS (Self, "");

      --  Everything derived from the document goes with it: the cached
      --  measurements would otherwise report the old size until another
      --  layout ran, and the offset would scroll an empty view.
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Set_Scroll_Offset_Y (Self, 0.0);

      --  Styling belongs to whoever applied it, and stays.
      Mark_Dirty (Self);
   end Clear;

   procedure Set_Content_Scale
     (Self  : in out Html_View;
      Scale : Pixel_Type)
   is
      New_Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Scale);
   begin
      if abs (Self.Content_Scale - New_Scale) <= 0.0001 then
         return;
      end if;

      Self.Content_Scale := New_Scale;
      Mark_Dirty (Self);
   end Set_Content_Scale;

   function Get_Content_Scale (Self : Html_View) return Pixel_Type is
   begin
      return Self.Content_Scale;
   end Get_Content_Scale;

   procedure Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
   is
   begin
      Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   function Connect_Link_Click
     (Self : in out Html_View; CB : Link_Click_Callback)
      return Link_Click_Signals.Connection_Id
   is
   begin
      return Self.Link_Click.Connect (CB);
   end Connect_Link_Click;

   procedure Disconnect_Link_Click
     (Self : in out Html_View; Id : Link_Click_Signals.Connection_Id)
   is
   begin
      Self.Link_Click.Disconnect (Id);
   end Disconnect_Link_Click;

   procedure Set_On_Load_Asset
     (Self     : in out Html_View;
      Callback : Asset_Load_Callback)
   is
   begin
      Self.On_Load_Asset := Callback;
      Drop_Image_Cache (Self);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Mark_Dirty (Self);
   end Set_On_Load_Asset;

   procedure Set_On_Load_Resource
     (Self     : in out Html_View;
      Callback : Resource_Load_Callback)
   is
   begin
      Self.On_Load_Resource := Callback;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_On_Load_Resource;

   --  The default sheet's text, and the same closed at its end, as a
   --  document's sheets are; its imports are not followed.
   procedure Set_Default_Text (Self : in out Html_View; CSS : String) is
      function No_Fetch (Reference, Media : String) return String is
         pragma Unreferenced (Reference, Media);
      begin
         return "";
      end No_Fetch;
      Spent  : Adi.CSS_Imports.Budget;
      Closed : Unbounded_String;
   begin
      Self.Default_CSS := To_Unbounded_String (CSS);
      if CSS'Length > 0 then
         Adi.CSS_Imports.Expand (CSS, "", No_Fetch'Access, Spent, Closed);
      end if;
      Self.Default_Closed := Closed;
      Self.Default_Queries := Adi.CSS_Media.Queries (To_String (Closed));
      Self.Default_Counted := False;
   end Set_Default_Text;

   procedure Set_Default_Stylesheet
     (Self : in out Html_View;
      Path : String)
   is
   begin
      if Path'Length = 0 then
         Set_Default_Text (Self, "");
      else
         begin
            Set_Default_Text (Self, Read_File (Path));
         exception
            when others =>
               Adi.Log.Error
                 ("Html_View: failed to read default stylesheet: " & Path);
               Set_Default_Text (Self, "");
         end;
      end if;
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (Self : in out Html_View;
      CSS  : String)
   is
   begin
      Set_Default_Text (Self, CSS);
      if Length (Self.Source) > 0 then
         Parse_HTML (Self, To_String (Self.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (Self : Html_View) return String is
   begin
      return To_String (Self.Default_CSS);
   end Get_Default_Stylesheet;

   overriding procedure Build_Items (Self : in out Html_View) is
   begin
      Layout_And_Build (Self);
   end Build_Items;

   overriding procedure Layout (Self : in out Html_View) is
   begin
      null;
   end Layout;

   overriding function Measure_Content (Self : Html_View) return Size_2D is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      --  Before Layout_And_Build has run this reports a stub, so the parent
      --  flex has something to assign; afterwards the document size.
      --  Scroll_Content_H is independent of the slot.
      W : constant Pixel_Type :=
        (if Self.Cached_Content_W > 0.0 then Self.Cached_Content_W
         else 320.0);
      H : constant Pixel_Type :=
        (if Self.Cached_Content_H > 0.0 then Self.Cached_Content_H
         else 120.0);
   begin
      return Outer_Size ((W, H), Main_Style);
   end Measure_Content;

   --  Opens or closes the details element whose shown summary is
   --  Summary: the document is styled and laid out again.
   procedure Toggle_Summary (Self : in out Html_View; Summary : Positive) is
      Details : constant Natural := Details_Of_Summary (Self, Summary);
   begin
      if Details = 0 then
         return;
      end if;
      Self.Details.Reference (Details).Open := not Self.Details.Element (Details).Open;
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Drop_Cascades (Self);
      Self.Cached_Content_W := 0.0;
      Self.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Toggle_Summary;

   overriding procedure On_Mouse_Down
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      pragma Unreferenced (Clicks);
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      if Button /= Left_Button then
         return;
      end if;

      if Handle_Scroll_Mouse_Down (Self, X, Y, Button) then
         return;
      end if;

      if Href'Length > 0 then
         Self.Pressed_Is_Link := True;
         Self.Pressed_Href := To_Unbounded_String (Href);
      else
         Self.Pressed_Is_Link := False;
         Self.Pressed_Href := Null_Unbounded_String;
      end if;

      Self.Active_Node := Link_Node_At (Self, X, Y);
      Self.Pressed_Summary :=
        (if Href'Length = 0 and then Self.Active_Node /= 0
           and then Details_Of_Summary (Self, Self.Active_Node) /= 0
         then Self.Active_Node else 0);
      if Self.Dynamic_Rules and then Self.Active_Node /= 0 then
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Down;

   overriding procedure On_Mouse_Move
     (Self : in out Html_View;
      X, Y : Pixel_Type)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Move (Self, X, Y);

      if Href /= To_String (Self.Hovered_Href) then
         Self.Hovered_Href := To_Unbounded_String (Href);
         Mark_Dirty (Self);
      end if;

      declare
         Node : constant Natural := Link_Node_At (Self, X, Y);
      begin
         if Node /= Self.Hovered_Node then
            Self.Hovered_Node := Node;
            Mark_Dirty (Self);
         end if;
      end;
   end On_Mouse_Move;

   overriding procedure On_Mouse_Up
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Href : constant String := Find_Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Up (Self, Button);

      if Button = Left_Button
        and then Self.Pressed_Is_Link
        and then Href'Length > 0
        and then Href = To_String (Self.Pressed_Href)
        and then Self.Link_Click.Subscriber_Count > 0
      then
         declare
            S_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            H : constant String := Href;
            procedure Call (CB : Link_Click_Callback) is
            begin CB (S_H, H); end Call;
            procedure Emit is new Link_Click_Signals.For_Each (Call);
         begin
            Emit (Self.Link_Click);
         end;
      elsif Button = Left_Button and then Self.Pressed_Is_Link then
         Adi.Log.Debug ("Html_View: link click did not resolve on mouse up");
      elsif Button = Left_Button and then Self.Pressed_Summary /= 0
        and then Href'Length = 0
        and then Link_Node_At (Self, X, Y) = Self.Pressed_Summary
      then
         Toggle_Summary (Self, Self.Pressed_Summary);
      end if;

      Self.Pressed_Is_Link := False;
      Self.Pressed_Summary := 0;
      Self.Pressed_Href := Null_Unbounded_String;
      if Self.Active_Node /= 0 then
         Self.Active_Node := 0;
         Mark_Dirty (Self);
      end if;
   end On_Mouse_Up;

end Adi.Widget.Html_View;
