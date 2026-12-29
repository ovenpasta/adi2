--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Exceptions;
with Ada.Strings;
with Ada.Unchecked_Deallocation;
with Adi.Build_Profile;
with Adi.Bidi;
with Adi.Clock;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.CSS_Imports;
with Adi.Dispatch;
with Adi.Log;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.OS;
with Adi.SDL.TTF;           use Adi.SDL.TTF;

with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Documents;
with Adi.Widget.Html_View.Images;      use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Layout_Blocks; use Adi.Widget.Html_View.Layout_Blocks;
with Adi.Widget.Html_View.Layout_Positioned; use Adi.Widget.Html_View.Layout_Positioned;
with Adi.Widget.Html_View.Lines;          use Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Layout_Types; use Adi.Widget.Html_View.Layout_Types;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Parser;      use Adi.Widget.Html_View.Parser;
with Adi.Widget.Html_View.Selection;
with Adi.Widget.Html_View.Sheets;      use Adi.Widget.Html_View.Sheets;
with Adi.Widget.Html_View.Work;

package body Adi.Widget.Html_View is

   --  Of what is around the document.
   No_Parent_Style : constant Resolved_Style := (others => <>);

   overriding procedure Initialize (Owner : in out Document_Owner) is
   begin
      Documents.Open (Owner);
   end Initialize;

   overriding procedure Finalize (Owner : in out Document_Owner) is
   begin
      Documents.Close (Owner);
   end Finalize;

   --  What changes or re-enters the document is refused while it is
   --  lent to the work reading, laying out or drawing it: a callback
   --  reaching it from that work would replace what the work holds.
   --  Two drops out of memory in a row may leave the view without a
   --  document: a call that changes or lays it out makes one first.
   procedure Refuse_If_Busy (Self : in out Html_View) is
   begin
      if Documents.Busy (Self.Doc_Owner) then
         raise Document_Busy with
           "Html_View: its document is being read, laid out or drawn";
      end if;
      Documents.Ensure (Self.Doc_Owner);
   end Refuse_If_Busy;

   --  Moves the scroll offset inside the view's work, where observers
   --  must not run; Announce_Scroll tells them once it is done.
   procedure Move_Scroll (Self : in out Html_View; To : Pixel_Type) is
   begin
      if Self.Scroll_Offset_Y /= To then
         if not Self.Scroll_Moved then
            Self.Scroll_Moved := True;
            Self.Scroll_Moved_From := Self.Scroll_Offset_Y;
         end if;
         Self.Scroll_Offset_Y := To;
         Update_Scrollbar_Geometry (Self);
      end if;
   end Move_Scroll;

   procedure Announce_Scroll (Self : in out Html_View) is
      To : constant Pixel_Type := Self.Scroll_Offset_Y;
   begin
      if Self.Scroll_Moved then
         Self.Scroll_Moved := False;
         Self.Scroll_Offset_Y := Self.Scroll_Moved_From;
         Set_Scroll_Offset_Y (Self, To);
      end if;
   end Announce_Scroll;

   --  The document dropped whole for an empty one, with what the widget
   --  shows of it; the view's settings and connections stay. Nothing of
   --  the old one is used again, as a failure may have left any of it
   --  half built: its tree, sheets, cascade, caches, measurements and
   --  layout go together (Documents.Replace).
   procedure Drop_Document (Self : in out Html_View) is
   begin
      Documents.Replace (Self.Doc_Owner);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Clear_Items (Self);
      Move_Scroll (Self, 0.0);
      Mark_Dirty (Self);
   end Drop_Document;

   --  A new document set (Set_HTML, Clear): the old one dropped whole,
   --  its images given up first, as a freed container need not release
   --  what it holds. Hit testing reads what the pointer met in it until
   --  the next layout, so that is kept: the link pressed and hovered,
   --  and, for a document to be read (Reading, Set_HTML), the links laid
   --  out; for Clear, which reads none, the element hovered and active,
   --  which reading a document starts afresh (Parse_HTML). So are the
   --  sizes texts were measured at, which name no style value and hold
   --  for any document.
   procedure Replace_Document (Self : in out Html_View; Reading : Boolean) is
      Hovered_Href    : constant Unbounded_String := Self.Doc.Hovered_Href;
      Pressed_Href    : constant Unbounded_String := Self.Doc.Pressed_Href;
      Pressed_Is_Link : constant Boolean := Self.Doc.Pressed_Is_Link;
      Hovered_Node    : constant Natural := Self.Doc.Hovered_Node;
      Active_Node     : constant Natural := Self.Doc.Active_Node;
      Links           : Link_Fragment_Vectors.Vector;
      Measures        : Measure_Maps.Map;
      --  On the heap: some 8 KiB.
      type Faces_Access is access Measure_Face_Array;
      procedure Free is new Ada.Unchecked_Deallocation (Measure_Face_Array, Faces_Access);
      Faces           : Faces_Access := new Measure_Face_Array'(Self.Doc.Measure_Faces);
      Face_Count      : constant Natural := Self.Doc.Measure_Face_Count;
      Last_Face       : constant Natural := Self.Doc.Last_Measure_Face;
      Fonts           : constant Adi.Font.Font_Generation := Self.Doc.Measure_Fonts;
   begin
      Drop_Image_Cache (Self);
      if Reading then
         Links.Move (Self.Doc.Links);
      end if;
      Measures.Move (Self.Doc.Measures);
      Drop_Document (Self);
      Self.Doc.Hovered_Href := Hovered_Href;
      Self.Doc.Pressed_Href := Pressed_Href;
      Self.Doc.Pressed_Is_Link := Pressed_Is_Link;
      if not Reading then
         Self.Doc.Hovered_Node := Hovered_Node;
         Self.Doc.Active_Node := Active_Node;
      end if;
      Self.Doc.Links.Move (Links);
      Self.Doc.Measures.Move (Measures);
      Self.Doc.Measure_Faces := Faces.all;
      Free (Faces);
      Self.Doc.Measure_Face_Count := Face_Count;
      Self.Doc.Last_Measure_Face := Last_Face;
      Self.Doc.Measure_Fonts := Fonts;
   end Replace_Document;

   --  Reports waiting to be emitted, each with its view: emitted from
   --  Adi.Dispatch, outside the view's work, so a handler may set a new
   --  document or destroy the view. Main thread, as widgets are.
   type Pending_Report;
   type Pending_Access is access Pending_Report;
   type Pending_Report is record
      View   : Html_View_Handle;
      Report : Failure_Report;
      --  The view's Document_Set when it failed: a report for a document
      --  set over since is dropped.
      Set    : Document_Generation;
      Next   : Pending_Access;
   end record;

   procedure Free is new Ada.Unchecked_Deallocation (Pending_Report, Pending_Access);

   --  First and last waiting, in the order the failures came.
   First_Pending, Last_Pending : Pending_Access;

   procedure Emit_Reports is
      --  Taken whole: failures a handler causes wait for the next drain.
      P : Pending_Access := First_Pending;
   begin
      First_Pending := null;
      Last_Pending := null;
      while P /= null loop
         declare
            Next : constant Pending_Access := P.Next;
         begin
            if Widget_Stores.Get (P.View.Id) /= null
              and then Html_View (Widget_Stores.Get (P.View.Id).all).Document_Set = P.Set
            then
               declare
                  --  Pinned: a handler may destroy the view.
                  Ref    : constant Widget_Ref := Borrow (To_Widget_Handle (P.View));
                  Report : constant Failure_Report := P.Report;
                  H      : constant Html_View_Handle := P.View;
                  procedure Call (CB : Failure_Callback) is
                  begin
                     CB (H, Report);
                  end Call;
                  procedure Emit is new Failure_Signals.For_Each (Call);
               begin
                  Free (P);
                  P := Next;
                  Emit (Html_View (Ref.Ptr.all).Failure_Signal);
               end;
            else
               Free (P);
               P := Next;
            end if;
         end;
      end loop;
   exception
      --  A handler's exception propagates; the reports after it go.
      when others =>
         while P /= null loop
            declare
               Next : constant Pending_Access := P.Next;
            begin
               Free (P);
               P := Next;
            end;
         end loop;
         raise;
   end Emit_Reports;

   procedure Queue_Report (Self : Html_View) is
      P : Pending_Access;
   begin
      if Self.Failure_Signal.Subscriber_Count = 0 then
         return;
      end if;
      P := new Pending_Report'
        (View   => Try_As_Html_View (Get_Handle (Widget'Class (Self))),
         Report => Self.Failure,
         Set    => Self.Document_Set,
         Next   => null);
      if Last_Pending = null then
         First_Pending := P;
      else
         Last_Pending.Next := P;
      end if;
      Last_Pending := P;
      --  Posted for each report: should another posted procedure raise
      --  ahead of it in a Drain, the reports wait for the next report's
      --  post. A run that finds none does nothing.
      Adi.Dispatch.Post (Emit_Reports'Access);
   end Queue_Report;

   --  Reads the failure document, if any, in place of the dropped one;
   --  one that fails too is dropped in turn, the view left empty until
   --  the next document. An application callback's exception propagates.
   procedure Read_Failure_Document (Self : in out Html_View) is
   begin
      if Length (Self.Failure_HTML) = 0 or else Self.Failure_Doc_Failed then
         return;
      end if;
      Self.Doc.Source := Self.Failure_HTML;
      Self.Doc.Failure_Document := True;
      Parse_HTML (Self, To_String (Self.Failure_HTML));
   exception
      when E : others =>
         Drop_Document (Self);
         Self.Failure_Doc_Failed := True;
         if Self.Callback_Raised then
            Self.Callback_Raised := False;
            raise;
         end if;
         Adi.Log.Error ("Html_View: the failure document failed too: "
                        & Ada.Exceptions.Exception_Name (E));
   end Read_Failure_Document;

   --  The failure boundary, entered from a handler once the stack has
   --  unwound to the view's own entry point: the document is dropped;
   --  then, under Contain, the failure is recorded, logged and queued
   --  for Failure, and the failure document read, unless the document
   --  that failed was it; under Propagate, or for an exception an
   --  application callback raised, the exception goes on.
   procedure Fail
     (Self  : in out Html_View;
      Stage : Failure_Stage;
      E     : Ada.Exceptions.Exception_Occurrence)
     with No_Inline;

   procedure Fail
     (Self  : in out Html_View;
      Stage : Failure_Stage;
      E     : Ada.Exceptions.Exception_Occurrence)
   is
      Saved         : Ada.Exceptions.Exception_Occurrence;
      From_Callback : constant Boolean := Self.Callback_Raised;
      Was_Failure   : constant Boolean :=
        Self.Doc /= null and then Self.Doc.Failure_Document;
   begin
      Ada.Exceptions.Save_Occurrence (Saved, E);
      Self.Callback_Raised := False;
      --  A view's work is entered outside any write scope. A scope is
      --  left by its guard's finalization, which unwinding normally runs,
      --  an overflow's included; this backstop is for an unwinding that
      --  could not finalize a frame (no stack left to run it), which no
      --  test reaches: without it the next application intern would go
      --  to the dropped document's arena.
      Adi.Value_Arenas.Leave (Adi.Value_Arenas.Global_Values);
      if Self.Doc /= null then
         case Stage is
            when Loading    => Work.End_Load (Self);
            when Laying_Out => Work.End_Layout (Self);
            when others     => null;
         end case;
      end if;
      Drop_Document (Self);
      Self.Failure :=
        (Stage   => Stage,
         Name    => To_Unbounded_String (Ada.Exceptions.Exception_Name (Saved)),
         Message => To_Unbounded_String (Ada.Exceptions.Exception_Message (Saved)));
      if From_Callback or else Self.Policy = Propagate then
         Ada.Exceptions.Reraise_Occurrence (Saved);
      end if;
      Adi.Log.Error
        ("Html_View: the document failed "
         & (case Stage is
               when Loading    => "loading",
               when Laying_Out => "laying out",
               when Drawing    => "drawing",
               when No_Failure => "")
         & " and was dropped: " & Ada.Exceptions.Exception_Information (Saved));
      Queue_Report (Self);
      if Was_Failure then
         Self.Failure_Doc_Failed := True;
      end if;
      --  Drawing reaches no callback: the failure document is read by
      --  the next layout.
      if Stage = Drawing then
         Self.Failure_Doc_Pending := True;
      else
         Read_Failure_Document (Self);
      end if;
   end Fail;

   --  Parse_HTML within the failure boundary. The view is pinned past the
   --  borrow, so the scroll reset is told on every way out, outside the
   --  work.
   procedure Read_Document (Self : in out Html_View; Source : String) is
      Pin : Widget_Pin (Self'Access);
      pragma Unreferenced (Pin);
   begin
      declare
         Hold : Documents.Borrow (Self.Doc_Owner'Access);
         pragma Unreferenced (Hold);
      begin
         --  Read again, the document has new nodes.
         Self.Doc.Selected := (others => <>);
         Self.Doc.Anchor := (others => <>);
         Self.Doc.Gesture := No_Gesture;
         Self.Doc.Layout_Cache.Runs.Clear;
         Self.Doc.Layout_Cache.Links.Clear;
         Parse_HTML (Self, Source);
      exception
         when E : others =>
            Fail (Self, Loading, E);
      end;
      Announce_Scroll (Self);
   exception
      when others =>
         Announce_Scroll (Self);
         raise;
   end Read_Document;

   --  The link fragment under (X, Y), or 0; none under a scrollbar, which
   --  takes the presses on it (Handle_Scroll_Mouse_Down).
   --  A link under it wins over a summary's box, which may be laid out
   --  after the links inside it.
   function Link_Index_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      function Holds (G : Rectangle) return Boolean is
        (X >= G.X and then X <= G.X + G.Width
         and then Y >= G.Y and then Y <= G.Y + G.Height);

      Summary : Natural := 0;
   begin
      if Self.Doc = null
        or else (Self.Scroll_Show_Bar and then Holds (Self.Scroll_Track_Geom))
        or else (Self.Scroll_X_Show_Bar and then Holds (Self.Scroll_X_Track_Geom))
      then
         return 0;
      end if;
      --  Last first: what was laid out later is drawn on top.
      for I in reverse 1 .. Natural (Self.Doc.Links.Length) loop
         declare
            G : constant Rectangle := Self.Doc.Links.Element (Positive (I)).Geometry;
         begin
            if Has_Visible_Area (G) and then Holds (G) then
               if Length (Self.Doc.Links.Element (Positive (I)).Href) > 0 then
                  return I;
               elsif Summary = 0 then
                  Summary := I;
               end if;
            end if;
         end;
      end loop;

      return Summary;
   end Link_Index_At;

   function Link_At
     (Self : Html_View;
      X, Y : Pixel_Type) return String
   is
      I : constant Natural := Link_Index_At (Self, X, Y);
   begin
      return (if I = 0 then "" else To_String (Self.Doc.Links (I).Href));
   end Link_At;

   function Document_Scope
     (Doc : not null Document_Access; Has_Content : Boolean)
      return Adi.Value_Arenas.Value_Arena is
     (if Has_Content or else Adi.Value_Arenas.Is_Open (Doc.Values)
      then Document_Values (Doc) else Adi.Value_Arenas.Global_Values);

   function Document_Values
     (Doc : not null Document_Access) return Adi.Value_Arenas.Value_Arena is
   begin
      if not Adi.Value_Arenas.Is_Open (Doc.Values) then
         Doc.Values := Adi.Value_Arenas.Open;
      end if;
      return Doc.Values;
   end Document_Values;

   --  The a element under (X, Y), or 0.
   function Link_Node_At
     (Self : Html_View;
      X, Y : Pixel_Type) return Natural
   is
      I : constant Natural := Link_Index_At (Self, X, Y);
   begin
      return (if I = 0 then 0 else Self.Doc.Links (I).Node);
   end Link_Node_At;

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
      --  its own, drawn by its renderer, and not the page's to inherit;
      --  html's `box-sizing: inherit` is the document's initial value.
      Text_Part_Style : Resolved_Style renames C.Text_Part_Style;
      Content          : Rectangle renames C.Content;
      Root_Font_Px     : Pixel_Type renames C.Root_Font_Px;

      Document_Rules   : Rule_Slots renames C.Document_Rules;
      Document_Style   : Resolved_Style renames C.Document_Style;
      Body_Style       : Resolved_Style renames C.Body_Style;
      Body_Box         : Boolean;
      --  The item painting the canvas, or 0.
      Canvas_Index     : Natural renames C.Canvas_Index;
      --  The element whose background the canvas took, html or body, or
      --  0: its own box paints none.
      Canvas_Node      : Natural renames C.Canvas_Node;
      Flow_Items       : Natural renames C.Flow_Items;

      Flow : Flow_State renames C.Flow;

      --  Panels of elements with a mask-image, each followed by the
      --  item its mask is drawn in, filled once the layout is final.
      Masked : Node_Index_Vectors.Vector renames C.Masked;

      --  Bidi: the document may hold what needs reordering.
      Bidi_Gate   : Boolean renames C.Bidi_Gate;

      Y : Pixel_Type renames Flow.Y;
      Current_Line_Align   : Text_Align_Value renames Flow.Current_Line_Align;
      Current_Line_RTL     : Boolean renames Flow.Current_Line_RTL;

      Values : Adi.Value_Arenas.Write_Scope
        (Document_Scope (Self.Doc, Has_Content => Length (Self.Doc.Source) > 0));
      pragma Unreferenced (Values);
   begin
      C.View := Self'Unchecked_Access;
      C.Result := Result'Unrestricted_Access;
      --  Current_Key has resolved the text part outside any scope before
      --  this runs; an asset callback asked since (by Keep_Trials, or by
      --  the pass before a second one for bidi) may restyle the view, and
      --  then it resolves here.
      declare
         Widget_Style : Outside;
         pragma Unreferenced (Widget_Style);
      begin
         Text_Part_Style :=
           (Ref (Get_Resolved_Part_Handle (Self, Text_Part)).all
            with delta Opacity    => Opacity_Opaque,
                       Visibility => Visibility_Visible,
                       Box_Sizing => Document_Box_Sizing);
      end;
      Content := Content_Box (Self.Geometry, Main_Style);
      Root_Font_Px :=
        Pixel_Type'Max
          (1.0,
           Html_Root_Font_Size_Px
             (Self.Doc.Root_Font_Size,
              Self.Content_Scale,
              Content.Width,
              Content.Height));
      Document_Rules := Tag_Default_Slots ("html");
      Flow.Block_Right := Content.Width;
      Bidi_Gate := Bidi_Possible (Self);

      Self.Stats.Bidi_Blocks := 0;
      Self.Stats.Bidi_Unordered := 0;
      Self.Stats.Bidi_Undrawn := 0;
      Self.Doc.Float_Steps := 0;
      Result.Items.Clear;
      Result.Links.Clear;
      Result.Runs.Clear;
      Result.Targets.Clear;
      Result.Text_Breaks :=
        Text_Break_Vectors.To_Vector
          (No_Break, Ada.Containers.Count_Type (Self.Doc.Source_Nodes));
      Result.Strips.Clear;
      --  A placeholder so every index below lines up; emission gives it
      --  the widget's own box, which is not part of the document.
      Result.Items.Append
        (Make_Panel (Main_Part, (0.0, 0.0, 0.0, 0.0), 0));

      if not Has_Visible_Area (Content) then
         return;
      end if;

      if not Self.Doc.Nodes.Is_Empty then
         Document_Rules := Element_Cascade_Rules (Self, 1);
      end if;

      --  The lines the view's text part has are around the document.
      Carry_Decorations (C, Text_Part_Style, No_Parent_Style);
      Document_Style := Resolve_Element_Style (Document_Rules, Text_Part_Style, True);
      Cascade_Font_Size (C, Document_Style, Text_Part_Style);

      --  html, in the initial containing block, takes its direction from
      --  body (CSS Writing Modes 3, 8), and its background goes to the
      --  canvas, or body's where html has none (CSS Backgrounds 3,
      --  2.11.2): a body with a box, as Chromium has it. body's style is
      --  of html's computed one.
      Body_Box := False;
      if Self.Doc.Body_Element /= 0 then
         Ensure_Cascade (Self, Self.Doc.Body_Element);
         Body_Style := Resolve_Element_Style (Self, Self.Doc.Body_Element, Document_Style, True);
         Body_Box := Body_Style.Display not in Display_None | Display_Contents;
         if Body_Box then
            Document_Style.Direction := Body_Style.Direction;
         end if;
      end if;
      C.Root_Direction := Document_Style.Direction;

      --  html's percentage height is of the initial containing block,
      --  the view's content box, which is definite (CSS 2.1 10.1).
      C.Block_Def_H := Content.Height;

      Flow.Strut := Line_Of (C, Document_Style);
      Flow.Current_Line := Strut_Extent (C);
      Current_Line_Align := Document_Style.Text_Align;
      Current_Line_RTL := Document_Style.Direction = Dir_RTL;

      if Natural (Self.Doc.Nodes.Length) > 0 and then Document_Style.Display /= Display_None then
         --  The canvas, behind everything, takes html's background; else
         --  body's, where html's is transparent and none. The element it
         --  came from paints none of its own. html's opacity applies to
         --  it, and no visibility: Chromium paints it under a hidden root.
         declare
            function Painted (S : Resolved_Style) return Boolean is
              (S.Background_Color /= Default_Background
               or else S.Background_Image /= Default_Background_Image);
            From : constant Resolved_Style :=
              (if Painted (Document_Style) or else not Body_Box
               then Document_Style else Body_Style);
         begin
            if Painted (From) then
               Canvas_Node := (if Painted (Document_Style) then 1 else Self.Doc.Body_Element);
               declare
                  Canvas : Resolved_Style;
                  It     : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
               begin
                  Canvas.Background_Color := Used_Color (From.Background_Color, From.Color);
                  Canvas.Background_Image := From.Background_Image;
                  Canvas.Background_Geometry := From.Background_Geometry;
                  --  What its images' currentcolor and em are of.
                  Canvas.Color := From.Color;
                  Canvas.Font_Size := From.Font_Size;
                  Canvas.Opacity := Document_Style.Opacity;
                  It.Has_Style_Override := True;
                  It.Style_Override := Intern_Used (Canvas);
                  It.Text_Offset_Y := -1.0;
                  Result.Items.Append (It);
                  Canvas_Index := Natural (Result.Items.Last_Index);
               end;
            end if;
         end;

         if Self.Doc.Nodes (1).Kind = Element_Node then
            Layout_Node (C, 1, Text_Part_Style, "");
         end if;
      end if;

      Flush_Pending_Margin (C);
      Finalize_Line (C);

      --  The flow's own items: absolutes scroll, but do not size the
      --  document for a container that measures it.
      Flow_Items := Natural (Result.Items.Length);
      Lay_Out_Absolutes (C);
      Resolve_Moves (C);
      Leave_Out_Captions (C);
      Apply_Shifts (C);

      declare
         Content_End_Y : Pixel_Type :=
           (if Has_Line_Content (C) then Y + Height (Flow.Current_Line) else Y);
         --  The quirks-mode fill is the view's height, not the content's:
         --  the measured height leaves it out (Layout_Blocks.Fill_Box).
         Flow_End_Y    : Pixel_Type :=
           (if C.Unfilled_Bottom >= 0.0 then C.Unfilled_Bottom else Content_End_Y);

         --  What a box clips does not reach past it (CSS Overflow
         --  3, 2.2): it adds to no scrollable overflow outside.
         function Bottom (It : Item) return Pixel_Type is
           (if It.Has_Clip
            then Pixel_Type'Min
                   (It.Geometry.Y + It.Geometry.Height, It.Clip.Y + It.Clip.Height)
            else It.Geometry.Y + It.Geometry.Height);

         procedure Reach_Flow_End is
         begin
            for I in 2 .. Flow_Items loop
               if Bottom (Result.Items (I)) > Flow_End_Y
                 and then not C.Filled_Panels.Contains (I)
               then
                  Flow_End_Y := Bottom (Result.Items (I));
               end if;
            end loop;
         end Reach_Flow_End;

         --  A transform moves what is drawn and what scrolls, and
         --  leaves the flow: its end is found before the move, clipped
         --  as it then is.
         procedure Move_Layers with No_Inline is
            Whole : constant Link_Fragment_Vectors.Vector := Result.Links;
         begin
            Apply_Clips (C);
            Reach_Flow_End;
            Result.Links := Whole;
            for It of Result.Items loop
               It.Has_Clip := False;
            end loop;
            Apply_Moves (C);
         end Move_Layers;
      begin
         if C.Moved then
            Move_Layers;
         end if;
         for Panel of Masked loop
            Fill_Mask (C, Panel);
         end loop;
         Apply_Clips (C);
         if not C.Moved then
            Reach_Flow_End;
         end if;
         for I in 2 .. Natural (Result.Items.Length) loop
            Content_End_Y := Pixel_Type'Max (Content_End_Y, Bottom (Result.Items (I)));
         end loop;

         Result.Scroll_H :=
           Pixel_Type'Max (Content.Height, Content_End_Y);
         if Canvas_Index > 0 then
            Result.Items.Reference (Canvas_Index).Geometry :=
              (0.0, 0.0, Content.Width, Result.Scroll_H);
            Result.Canvas_Area := Result.Items (Canvas_Index).Geometry;
            if C.Root_Panel /= 0 then
               declare
                  Outer  : constant Rectangle := Result.Items (C.Root_Panel).Geometry;
                  Border : constant Edge_Pixels := Border_Edges (C, Document_Style);
               begin
                  Result.Canvas_Area :=
                    (X      => Outer.X + Border.Left,
                     Y      => Outer.Y + Border.Top,
                     Width  => Pixel_Type'Max (0.0, Outer.Width - Across (Border)),
                     Height => Pixel_Type'Max (0.0, Outer.Height - Down (Border)));
               end;
            end if;
         end if;
         Result.Root_Font_Px := Root_Font_Px;

         --  Track the document's intrinsic size so Measure_Content can
         --  return it.  Cached_Content_H is the real (un-clamped) bottom
         --  of the last block — what the parent flex should size to,
         --  not the max(viewport, content) value that Scroll_Content_H
         --  holds for scrollbar math.
         Result.Content_W := Content.Width;
         Result.Content_H := Pixel_Type'Max (0.0, Flow_End_Y);
      end;

      for T of Result.Targets loop
         T.Y := T.Y + (if T.Item <= Natural (Result.Items.Length)
                       then Result.Items (T.Item).Geometry.Y else Result.Scroll_H);
      end loop;

      Load_Backgrounds (Self, Result, C.Absent_Images);

      --  Reordered once what the flow reaches is measured: absolutes
      --  then paint among it.
      Order_Paint (C);

      Result.Viewport_H := Content.Height;
      --  Reached only when the widget had somewhere to lay out. An early
      --  return leaves the previous metrics standing, as before.
      Result.Sized := True;
      declare
         Steps : constant Natural := Self.Doc.Float_Steps;
      begin
         Self.Doc.Float_Steps := 0;
         Work.Charge (Self.Doc, Float_Phase, Steps);
      end;
   end Layout_Document;

   overriding function Background_Layers
     (Self : in out Html_View; Index : Positive; Shape : Rectangle; Radii : Corner_Pixels)
      return Painted_Layer_Vectors.Vector is
     (Painted_Layers (Self, Index, Shape, Radii));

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

      Selecting : constant Boolean :=
        Selection.Precedes (Self.Doc.Selected.First, Self.Doc.Selected.Last);
      --  The last highlight, on whole pixels, and its item while the next
      --  text beside it may share it: nothing was drawn since.
      Last   : Rectangle := (others => 0.0);
      Shared : Natural := 0;

      --  The highlight of text item It, placed: added before it, or
      --  the last one widened over it. Beside another on its line it
      --  starts at that one's edge, so no pixel between them is painted
      --  twice or left out.
      procedure Add_Highlight (It : Item) is
         --  To the 64th first: the bands of a line's texts, each found
         --  from its own, differ by a rounding.
         function Snap (V : Pixel_Type) return Pixel_Type is
           (Pixel_Type (Device_Round (Pixel_Type'Rounding (V * 64.0) / 64.0)));
         Band        : Rectangle;
         Top, Height : Pixel_Type;
         From, To    : Natural := 0;
         Edge, Left, Right : Pixel_Type;
         Beside      : Boolean := False;
      begin
         if It.Source > 0 then
            Selection.Selected_Columns
              (Self.Doc.all, L.Runs (It.Source), Length (It.Text_Content), From, To);
         end if;
         if From = To then
            Shared := 0;
            return;
         end if;
         Band := Selection.Line_Band (L.Runs (It.Source), It);
         --  Text taller than its line is covered whole, as in browsers.
         Top := Snap (Pixel_Type'Min (Band.Y, It.Geometry.Y));
         Height :=
           Snap (Pixel_Type'Max (Band.Y + Band.Height, It.Geometry.Y + It.Geometry.Height)) - Top;
         Edge := Snap (Selection.Edge_Of (Self, It, From));
         Right := Snap (Selection.Edge_Of (Self, It, To));
         Left := Pixel_Type'Min (Edge, Right);
         Right := Pixel_Type'Max (Edge, Right);
         if Last.Y = Top and then Last.Height = Height then
            if abs (Left - (Last.X + Last.Width)) <= 1.0 then
               Left := Last.X + Last.Width;
               Beside := True;
            elsif abs (Right - Last.X) <= 1.0 then
               Right := Last.X;
               Beside := True;
            end if;
         end if;
         Right := Pixel_Type'Max (Left, Right);
         if Beside and then Shared > 0
           and then Self.Items (Shared).Has_Clip = It.Has_Clip
           and then Self.Items (Shared).Clip = It.Clip
         then
            Last.Width := Last.Width + Right - Left;
            Last.X := Pixel_Type'Min (Last.X, Left);
            Self.Items.Reference (Shared).Geometry := Last;
         else
            Last := (Left, Top, Right - Left, Height);
            declare
               Panel : Item := Make_Panel (Selected_Part, Last, It.Z_Order);
            begin
               Panel.Has_Clip := It.Has_Clip;
               Panel.Clip := It.Clip;
               Add_Item (Self, Panel);
            end;
            Shared := Item_Count (Self);
         end if;
      end Add_Highlight;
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
                  if Selecting then
                     Add_Highlight (Placed_Item);
                  end if;
                  Add_Item (Self, Placed_Item);
               end if;
            end if;
         end;
      end loop;

      --  Hit testing cannot reach outside the viewport either, so the
      --  same band decides which links are worth keeping.
      Self.Doc.Links.Clear;
      for Frag of L.Links loop
         declare
            Placed_Frag : constant Rectangle := Placed (Frag.Geometry);
         begin
            if not Frag.Hidden and then Overlaps_Band (Placed_Frag) then
               Self.Doc.Links.Append
                 (Link_Fragment'(Geometry => Clipped (Placed_Frag),
                                 Href     => Frag.Href,
                                 Node     => Frag.Node,
                                 others   => <>));
            end if;
         end;
      end loop;
   end Emit_Items;

   --  Takes the document's extent from L, and no more of the scroll offset
   --  than it leaves.
   procedure Take_Extent (Self : in out Html_View; L : Document_Layout) is
   begin
      if L.Sized then
         Self.Scroll_Content_H  := L.Scroll_H;
         Self.Doc.Cached_Content_W  := L.Content_W;
         Self.Doc.Cached_Content_H  := L.Content_H;
         Self.Scroll_Viewport_H := L.Viewport_H;
         Move_Scroll
           (Self, Pixel_Type'Min (Self.Scroll_Offset_Y, Get_Scroll_Max_Offset_Y (Self)));
         Update_Scrollbar_Geometry (Self);
      end if;
   end Take_Extent;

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
         Root_Font  => Self.Doc.Root_Font_Size,
         Main_Style => Main_Style,
         Text_Style => Get_Resolved_Part_Handle (Self, Text_Part),
         States     => Current_States (Self));
   end Current_Key;

   --  The buffer must never have been rendered: rendering fills the
   --  TTF and font caches on the items it draws, and those belong to
   --  the copies in Self.Items, not to a layout that outlives them.
   function Unrendered (L : Document_Layout) return Boolean is
   begin
      return (for all It of L.Items =>
                Adi.Render.Is_Empty (It.Cached_TTF_Text)
                and then It.Cached_Font = null);
   end Unrendered;

   --  The sheet again for a viewport whose media queries answer
   --  otherwise than the one it was loaded for. The answers depend on
   --  the queries and the viewport alone, so they are asked again only
   --  for a viewport they were not given for; the queries' calc()
   --  expressions are the document's, read under its scope, where the
   --  first answer interned them.
   procedure Follow_Media (Self : in out Html_View) is
      use type Adi.CSS_Media.Viewport;
      View : constant Adi.CSS_Media.Viewport := Media_Viewport (Self);
   begin
      if Self.Doc.Media_Viewed and then View = Self.Doc.Media_View then
         return;
      end if;
      declare
         Values : Adi.Value_Arenas.Write_Scope
           (Document_Scope (Self.Doc, Has_Content => Length (Self.Doc.Source) > 0));
         pragma Unreferenced (Values);
      begin
         if Adi.CSS_Media.Answers (Self.Doc.Media_Queries, View)
              /= To_String (Self.Doc.Media_Answers)
         then
            Load_Combined_CSS (Self, To_String (Self.Doc.Document_CSS));
         else
            Self.Doc.Media_View := View;
            Self.Doc.Media_Viewed := True;
         end if;
      end;
   end Follow_Media;

   --  What of the measurements kept still holds for a layout of Key:
   --  none once anything a measurement reads has changed (the document,
   --  its styles, fonts, size, scale, what is hovered or pressed); else
   --  all but those of generated nodes, made again by each layout, those
   --  holding an image that has loaded since, and those that took one
   --  that went.
   procedure Keep_Trials (Self : in out Html_View; Key : Cache_Key) is
      Last_Node : constant Natural := Natural (Self.Doc.Nodes.Length);
      Env       : Cache_Key := Key;

      package Answer_Maps is new Ada.Containers.Indefinite_Hashed_Maps
        (Key_Type => String, Element_Type => Asset_State,
         Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
      --  Each image asked about once.
      Asked : Answer_Maps.Map;

      --  What the asset callback answers for Src now.
      function Answer (Src : Unbounded_String) return Asset_State is
         S : constant String := To_String (Src);
         C : constant Answer_Maps.Cursor := Asked.Find (S);
      begin
         if Answer_Maps.Has_Element (C) then
            return Answer_Maps.Element (C);
         end if;
         declare
            Now : constant Asset_State := Load_Asset (Self, S).State;
         begin
            Asked.Insert (S, Now);
            return Now;
         end;
      end Answer;
   begin
      Env.Valid := True;
      if not Self.Doc.Trials_Key.Valid or else Self.Doc.Trials_Key /= Env then
         Self.Doc.Trials.Clear;
         Self.Doc.Trials_Key := Env;
         return;
      end if;
      declare
         Position : Trial_Maps.Cursor := Self.Doc.Trials.First;
         Next     : Trial_Maps.Cursor;
         Dropped  : Boolean := True;
      begin
         while Trial_Maps.Has_Element (Position) loop
            Next := Trial_Maps.Next (Position);
            if Trial_Maps.Key (Position).Node > Last_Node
              or else (for some Src of Self.Doc.Trials.Constant_Reference (Position).Unloaded =>
                         Answer (Src) /= Pending)
              or else (for some Src of Self.Doc.Trials.Constant_Reference (Position).Failed =>
                         Answer (Src) /= Failed)
            then
               Self.Doc.Trials.Delete (Position);
            end if;
            Position := Next;
         end loop;
         --  Then those that took one gone, until none more go. A
         --  measurement takes those of nodes inside its own, which come
         --  later: from the last, one pass mostly does.
         while Dropped loop
            Dropped := False;
            Position := Self.Doc.Trials.Last;
            while Trial_Maps.Has_Element (Position) loop
               Next := Trial_Maps.Previous (Position);
               if (for some Key of Self.Doc.Trials.Constant_Reference (Position).Uses =>
                     not Self.Doc.Trials.Contains (Key))
               then
                  Self.Doc.Trials.Delete (Position);
                  Dropped := True;
               end if;
               Position := Next;
            end loop;
         end loop;
      end;
   end Keep_Trials;

   --  The element Scroll_To_Id takes for Id, or 0.
   function Target_Node (Self : Html_View; Id : String) return Natural is
      Nodes : Node_Vectors.Vector renames Self.Doc.Nodes;
   begin
      for I in 1 .. Self.Doc.Source_Nodes loop
         if Nodes (I).Kind = Element_Node and then Nodes (I).Attrs.Id_Attr = Id then
            return I;
         end if;
      end loop;
      for I in 1 .. Self.Doc.Source_Nodes loop
         if Nodes (I).Kind = Element_Node and then Nodes (I).Tag_Name = "a"
           and then Extract_Attribute (To_String (Nodes (I).Attrs.Raw_Attrs), "name") = Id
         then
            return I;
         end if;
      end loop;
      return 0;
   end Target_Node;

   --  Puts the document's target at the view's top, as L has it, unless
   --  the view was scrolled since it last did.
   procedure Follow_Target (Self : in out Html_View; L : Document_Layout) is
      Doc : Document_State renames Self.Doc.all;
   begin
      if Doc.Target = 0 or else not L.Sized then
         return;
      end if;
      if Doc.Target_Due or else Self.Scroll_Offset_Y = Doc.Target_Offset then
         Doc.Target_Due := False;
         for T of L.Targets loop
            if T.Node = Doc.Target and then Is_Scroll_Enabled_Y (Self) then
               Doc.Target_Offset :=
                 Pixel_Type'Max (0.0, Pixel_Type'Min (T.Y, L.Scroll_H - L.Viewport_H));
               Move_Scroll (Self, Doc.Target_Offset);
               return;
            end if;
         end loop;
      end if;
      Doc.Target := 0;
   end Follow_Target;

   --  Scrolls to the element Tab reached, as L has it: its middle to the
   --  view's, or its top where it is taller, unless it all shows.
   procedure Follow_Focus (Self : in out Html_View; L : Document_Layout) is
      Top    : Pixel_Type := Pixel_Type'Last;
      Bottom : Pixel_Type := 0.0;
   begin
      if not Self.Doc.Focus_Due or else not L.Sized then
         return;
      end if;
      Self.Doc.Focus_Due := False;
      for F of L.Links loop
         if F.Node = Self.Doc.Tab_From then
            Top := Pixel_Type'Min (Top, F.Geometry.Y);
            Bottom := Pixel_Type'Max (Bottom, F.Geometry.Y + F.Geometry.Height);
         end if;
      end loop;
      if Is_Scroll_Enabled_Y (Self)
        and then (Top < Self.Scroll_Offset_Y
                  or else Bottom > Self.Scroll_Offset_Y + L.Viewport_H)
      then
         Move_Scroll
           (Self,
            Pixel_Type'Max
              (0.0,
               Pixel_Type'Min
                 (Pixel_Type'Min (Top, (Top + Bottom - L.Viewport_H) / 2.0),
                  L.Scroll_H - L.Viewport_H)));
      end if;
   end Follow_Focus;

   procedure Layout_And_Build (Self : in out Html_View) is
      Laid_Out : Boolean := False;
   begin
      Work.Start_Layout (Self);
      Follow_Media (Self);
      declare
         Key : constant Cache_Key := Current_Key (Self);
      begin
      if not Self.Doc.Layout_Key.Valid or else Self.Doc.Layout_Key /= Key then
         Laid_Out := True;
         Self.Layout_Passes := Self.Layout_Passes + 1;
         --  Generated nodes go only with the cascade they came from.
         Follow_States (Self);
         if not Self.Doc.Generated_Current then
            Drop_Generated (Self);
            Self.Doc.Generated_Current := True;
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
               Layout_Document (Self, Self.Doc.Layout_Cache);
               --  The layout met what needs bidi reordering only as it
               --  went, a style with direction: rtl or generated text: once
               --  more with every block read for it.
               if Bidi_Possible (Self) /= Gate then
                  Self.Doc.Trials.Clear;
                  Layout_Document (Self, Self.Doc.Layout_Cache);
               end if;
            end;
            --  The measurements hold for what the layout left: fonts it
            --  loaded were loaded before anything measured with them.
            Self.Doc.Trials_Key := Current_Key (Self);
            Self.Stats.Layout_Time := Since (Started);
            Self.Stats.Text_Measures := Text_Measures - Measures;
            Self.Stats.Text_Time := Text_Time - Spent;
         end;
         Self.Stats.Layouts := Self.Stats.Layouts + 1;
         Work.End_Layout (Self);
         Self.Doc.Layout_Key := Key;
         pragma Assert (Unrendered (Self.Doc.Layout_Cache),
                        "a rendered layout must not be cached");
      end if;

      pragma Assert (Unrendered (Self.Doc.Layout_Cache),
                     "the cached layout must still be unrendered");
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         if Laid_Out or else Self.Doc.Target_Due then
            Follow_Target (Self, Self.Doc.Layout_Cache);
         end if;
         Take_Extent (Self, Self.Doc.Layout_Cache);
         Follow_Focus (Self, Self.Doc.Layout_Cache);
         Emit_Items (Self, Self.Doc.Layout_Cache);
         Self.Stats.Emit_Time := Since (Started);
      end;
      end;
   end Layout_And_Build;

   Default_Policy : Failure_Policy := Contain;

   procedure Set_Default_Failure_Policy (Policy : Failure_Policy) is
   begin
      Default_Policy := Policy;
   end Set_Default_Failure_Policy;

   function Create return Html_View_Access is
      Result : constant Html_View_Access := new Html_View;
   begin
      Register_Widget (Widget_Access (Result));
      return Result;
   end Create;

   ---------------
   -- Construct --
   ---------------

   procedure Construct (W : in out Html_View) is
   begin
      W.Policy := Default_Policy;
      Set_Flag (W, Clickable, True);
      Set_Flag (W, Focusable, True);
      --  No styles of its own: a fresh view brings neither appearance
      --  nor layout behaviour. Scrolling is opt-in, like any other
      --  widget -- declare overflow-y: auto to make it a viewport, or
      --  leave it visible to size the widget to its document.
   end Construct;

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
      if Self.Doc = null then
         return;
      end if;
      Self.Doc.Layout_Key.Valid := False;
      --  An image that arrives may change the document's height.
      Self.Doc.Cached_Content_W := 0.0;
      Self.Doc.Cached_Content_H := 0.0;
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
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned: reading the document reaches the resource
            --  callback, which may destroy the view.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_HTML (Html_View (Ref.Ptr.all), Source);
         end;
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
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned, as Set_HTML is.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Clear (Html_View (Ref.Ptr.all));
         end;
      end if;
   end Clear;

   function Scroll_To_Id (H : Html_View_Handle; Id : String) return Boolean is
   begin
      if Widget_Stores.Get (H.Id) = null then
         return False;
      end if;
      declare
         --  Pinned: going to the top reaches the scroll observers.
         Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
      begin
         return Scroll_To_Id (Html_View (Ref.Ptr.all), Id);
      end;
   end Scroll_To_Id;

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

   procedure Set_On_Load_Asset_Result
     (H : Html_View_Handle; Callback : Asset_Result_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_On_Load_Asset_Result (Html_View (Ptr.all), Callback);
      end if;
   end Set_On_Load_Asset_Result;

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
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned: reading the document reaches the resource
            --  callback, which may destroy the view.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_On_Load_Resource (Html_View (Ref.Ptr.all), Callback);
         end;
      end if;
   end Set_On_Load_Resource;

   procedure Set_Default_Stylesheet
     (H : Html_View_Handle; Path : String)
   is
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned: reading the document reaches the resource
            --  callback, which may destroy the view.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_Default_Stylesheet (Html_View (Ref.Ptr.all), Path);
         end;
      end if;
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (H : Html_View_Handle; CSS : String)
   is
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned: reading the document reaches the resource
            --  callback, which may destroy the view.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_Default_Stylesheet_String (Html_View (Ref.Ptr.all), CSS);
         end;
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
      Refuse_If_Busy (Self);
      Self.Failure := (others => <>);
      Self.Failure_Doc_Failed := False;
      Self.Failure_Doc_Pending := False;
      Self.Document_Set := Self.Document_Set + 1;
      Replace_Document (Self, Reading => True);
      Self.Doc.Source := To_Unbounded_String (Source);
      Announce_Scroll (Self);
      declare
         Started : constant Adi.Clock.Time := Adi.Clock.Now;
      begin
         Read_Document (Self, Source);
         --  Parse_HTML ends by loading the style, timed apart.
         Self.Stats.Parse_Time :=
           Duration'Max (0.0, Since (Started) - Self.Stats.Style_Time);
         Self.Stats.Nodes := Natural (Self.Doc.Nodes.Length);
      end;
      Mark_Dirty (Self);
   end Set_HTML;

   function Get_HTML (Self : Html_View) return String is
   begin
      return (if Self.Doc = null then "" else To_String (Self.Doc.Source));
   end Get_HTML;

   function Get_Document_Mode (Self : Html_View) return Document_Mode is
     (if Self.Doc = null then No_Quirks else Self.Doc.Mode);

   function Get_Document_Mode (H : Html_View_Handle) return Document_Mode is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then No_Quirks else Get_Document_Mode (Html_View (Ptr.all)));
   end Get_Document_Mode;

   procedure Set_Quirks_Detection (Self : in out Html_View; Detect : Boolean) is
   begin
      Refuse_If_Busy (Self);
      if Self.Quirks_Detection = Detect then
         return;
      end if;
      Self.Quirks_Detection := Detect;
      if Length (Self.Doc.Source) > 0 then
         Read_Document (Self, To_String (Self.Doc.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (Self : Html_View) return Boolean is (Self.Quirks_Detection);

   function Get_Refresh (Self : Html_View) return Adi.HTML_Refresh.Refresh is
     (if Self.Doc = null then Adi.HTML_Refresh.No_Refresh else Self.Doc.Refresh);

   function Get_Refresh (H : Html_View_Handle) return Adi.HTML_Refresh.Refresh is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Adi.HTML_Refresh.No_Refresh else Get_Refresh (Html_View (Ptr.all)));
   end Get_Refresh;

   procedure Set_Quirks_Detection (H : Html_View_Handle; Detect : Boolean) is
   begin
      if Widget_Stores.Get (H.Id) /= null then
         declare
            --  Pinned: reading the document reaches the resource
            --  callback, which may destroy the view.
            Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
         begin
            Set_Quirks_Detection (Html_View (Ref.Ptr.all), Detect);
         end;
      end if;
   end Set_Quirks_Detection;

   function Get_Quirks_Detection (H : Html_View_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Ptr /= null and then Html_View (Ptr.all).Quirks_Detection;
   end Get_Quirks_Detection;

   function Statistics (Self : Html_View) return Html_Statistics is
     (if Self.Doc = null then Self.Stats
      else (Self.Stats with delta
              Work_Budget      => Self.Doc.Work_Budget,
              Value_Bytes      => Adi.Value_Arenas.Charged_Bytes (Self.Doc.Values),
              Values_Refused   => Adi.Value_Arenas.Refusals (Self.Doc.Values),
              Resolved_Entries => Adi.Value_Arenas.Resolved_Entries (Self.Doc.Values),
              Resolved_Bytes   => Adi.Value_Arenas.Resolved_Bytes (Self.Doc.Values)));

   function Statistics (H : Html_View_Handle) return Html_Statistics is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then (others => <>) else Statistics (Html_View (Ptr.all)));
   end Statistics;

   procedure Clear (Self : in out Html_View) is
   begin
      Refuse_If_Busy (Self);
      Self.Failure := (others => <>);
      Self.Failure_Doc_Failed := False;
      Self.Failure_Doc_Pending := False;
      Self.Document_Set := Self.Document_Set + 1;
      Replace_Document (Self, Reading => False);
      Load_Combined_CSS (Self, "");
      Announce_Scroll (Self);

      --  Styling belongs to whoever applied it, and stays.
      Mark_Dirty (Self);
   end Clear;

   procedure Set_Failure_Policy (Self : in out Html_View; Policy : Failure_Policy) is
   begin
      Self.Policy := Policy;
   end Set_Failure_Policy;

   function Get_Failure_Policy (Self : Html_View) return Failure_Policy is (Self.Policy);

   procedure Set_Failure_HTML (Self : in out Html_View; Source : String) is
   begin
      Self.Failure_HTML := To_Unbounded_String (Source);
      Self.Failure_Doc_Failed := False;
   end Set_Failure_HTML;

   function Get_Failure_HTML (Self : Html_View) return String is
     (To_String (Self.Failure_HTML));

   function Last_Failure (Self : Html_View) return Failure_Report is (Self.Failure);

   procedure Connect_Failure
     (Self : in out Html_View; CB : Failure_Callback) is
   begin
      Self.Failure_Signal.Connect (CB);
   end Connect_Failure;

   function Connect_Failure
     (Self : in out Html_View; CB : Failure_Callback)
      return Failure_Signals.Connection_Id is
   begin
      return Self.Failure_Signal.Connect (CB);
   end Connect_Failure;

   procedure Disconnect_Failure
     (Self : in out Html_View; Id : Failure_Signals.Connection_Id) is
   begin
      Self.Failure_Signal.Disconnect (Id);
   end Disconnect_Failure;

   procedure Set_Failure_Policy (H : Html_View_Handle; Policy : Failure_Policy) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Failure_Policy (Html_View (Ptr.all), Policy);
      end if;
   end Set_Failure_Policy;

   function Get_Failure_Policy (H : Html_View_Handle) return Failure_Policy is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Contain else Html_View (Ptr.all).Policy);
   end Get_Failure_Policy;

   procedure Set_Failure_HTML (H : Html_View_Handle; Source : String) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Failure_HTML (Html_View (Ptr.all), Source);
      end if;
   end Set_Failure_HTML;

   function Get_Failure_HTML (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then "" else To_String (Html_View (Ptr.all).Failure_HTML));
   end Get_Failure_HTML;

   function Last_Failure (H : Html_View_Handle) return Failure_Report is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then (others => <>) else Html_View (Ptr.all).Failure);
   end Last_Failure;

   procedure Connect_Failure (H : Html_View_Handle; CB : Failure_Callback) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Failure (Html_View (Ptr.all), CB);
      end if;
   end Connect_Failure;

   function Connect_Failure
     (H : Html_View_Handle; CB : Failure_Callback)
      return Failure_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then Failure_Signals.No_Connection
              else Connect_Failure (Html_View (Ptr.all), CB));
   end Connect_Failure;

   procedure Disconnect_Failure
     (H : Html_View_Handle; Id : Failure_Signals.Connection_Id) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Failure (Html_View (Ptr.all), Id);
      end if;
   end Disconnect_Failure;

   procedure Select_All (H : Html_View_Handle) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Refuse_If_Busy (Html_View (Ptr.all));
         if Html_View (Ptr.all).Selectable then
            Selection.Select_All (Html_View (Ptr.all).Doc.all);
            Mark_Render_Dirty (Ptr.all);
         end if;
      end if;
   end Select_All;

   function Selected_Text (H : Html_View_Handle) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr = null then
         return "";
      end if;
      Refuse_If_Busy (Html_View (Ptr.all));
      return Selection.Text (Html_View (Ptr.all).Doc.all);
   end Selected_Text;

   function Find
     (H : Html_View_Handle; Text : String; Step : Find_Step := Find_Here) return Boolean is
   begin
      if Widget_Stores.Get (H.Id) = null then
         return False;
      end if;
      declare
         --  Pinned: scrolling reaches its observers.
         Ref : constant Widget_Ref := Borrow (To_Widget_Handle (H));
      begin
         Refuse_If_Busy (Html_View (Ref.Ptr.all));
         return Selection.Find (Html_View (Ref.Ptr.all), Text, Step);
      end;
   end Find;

   function Link_At (H : Html_View_Handle; X, Y : Pixel_Type) return String is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return (if Ptr = null then "" else Link_At (Html_View (Ptr.all), X, Y));
   end Link_At;

   procedure Set_Selectable (H : Html_View_Handle; Value : Boolean) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr = null then
         return;
      end if;
      declare
         View : Html_View renames Html_View (Ptr.all);
      begin
         Refuse_If_Busy (View);
         View.Selectable := Value;
         if not Value and then View.Doc /= null then
            View.Doc.Selected := (others => <>);
            View.Doc.Anchor := (others => <>);
            View.Doc.Gesture := No_Gesture;
            Mark_Render_Dirty (Ptr.all);
         end if;
      end;
   end Set_Selectable;

   function Is_Selectable (H : Html_View_Handle) return Boolean is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      return Ptr /= null and then Html_View (Ptr.all).Selectable;
   end Is_Selectable;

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
      Refuse_If_Busy (Self);
      Self.On_Load_Asset := Callback;
      Self.On_Load_Asset_Result := null;
      Drop_Image_Cache (Self);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Mark_Dirty (Self);
   end Set_On_Load_Asset;

   function Ask_Asset_Callback
     (Self : Html_View; H : Html_View_Handle; URI : String) return Asset_Result
   is
      Callback : Outside;
      pragma Unreferenced (Callback);
   begin
      if Self.On_Load_Asset_Result /= null then
         return Self.On_Load_Asset_Result (H, URI);
      elsif Self.On_Load_Asset /= null then
         --  The image callback's answer: an image or none yet.
         declare
            Img : constant Adi.Image.Image_Handle := Self.On_Load_Asset (H, URI);
         begin
            if Adi.Image.Is_Valid (Img) then
               return (State => Available, Image => Img);
            end if;
         end;
      end if;
      return (State => Pending);
   end Ask_Asset_Callback;

   procedure Set_On_Load_Asset_Result
     (Self     : in out Html_View;
      Callback : Asset_Result_Callback)
   is
   begin
      Refuse_If_Busy (Self);
      Self.On_Load_Asset_Result := Callback;
      Self.On_Load_Asset := null;
      Drop_Image_Cache (Self);
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Mark_Dirty (Self);
   end Set_On_Load_Asset_Result;

   procedure Set_On_Load_Resource
     (Self     : in out Html_View;
      Callback : Resource_Load_Callback)
   is
   begin
      Refuse_If_Busy (Self);
      Self.On_Load_Resource := Callback;
      if Length (Self.Doc.Source) > 0 then
         Read_Document (Self, To_String (Self.Doc.Source));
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
      Refuse_If_Busy (Self);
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
      if Length (Self.Doc.Source) > 0 then
         Read_Document (Self, To_String (Self.Doc.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet;

   procedure Set_Default_Stylesheet_String
     (Self : in out Html_View;
      CSS  : String)
   is
   begin
      Refuse_If_Busy (Self);
      Set_Default_Text (Self, CSS);
      if Length (Self.Doc.Source) > 0 then
         Read_Document (Self, To_String (Self.Doc.Source));
      end if;
      Mark_Dirty (Self);
   end Set_Default_Stylesheet_String;

   function Get_Default_Stylesheet (Self : Html_View) return String is
   begin
      return To_String (Self.Default_CSS);
   end Get_Default_Stylesheet;

   --  After a failure laying out: the document that replaces it laid
   --  out now, as the widget goes clean after Build_Items.
   procedure Lay_Out_Replacement (Self : in out Html_View)
     with No_Inline;

   procedure Lay_Out_Replacement (Self : in out Html_View) is
   begin
      Layout_And_Build (Self);
   exception
      when E : others =>
         Drop_Document (Self);
         Self.Failure_Doc_Failed := True;
         if Self.Callback_Raised then
            Self.Callback_Raised := False;
            raise;
         end if;
         Adi.Log.Error ("Html_View: the failure document failed too: "
                        & Ada.Exceptions.Exception_Name (E));
         Layout_And_Build (Self);
   end Lay_Out_Replacement;

   overriding procedure Build_Items (Self : in out Html_View) is
      Pin : Widget_Pin (Self'Access);
      pragma Unreferenced (Pin);
   begin
      Refuse_If_Busy (Self);
      declare
         Hold : Documents.Borrow (Self.Doc_Owner'Access);
         pragma Unreferenced (Hold);
      begin
         --  A failure while drawing left the failure document to read.
         if Self.Failure_Doc_Pending then
            Self.Failure_Doc_Pending := False;
            Read_Failure_Document (Self);
         end if;
         begin
            Layout_And_Build (Self);
         exception
            when E : others =>
               Fail (Self, Laying_Out, E);
               Lay_Out_Replacement (Self);
         end;
      end;
      Announce_Scroll (Self);
   exception
      when others =>
         Announce_Scroll (Self);
         raise;
   end Build_Items;

   overriding procedure Render_Content
     (Self : in out Html_View;
      Ctx  : in out Render_Context;
      Area : Rectangle)
   is
      Pin : Widget_Pin (Self'Access);
      pragma Unreferenced (Pin);
   begin
      Refuse_If_Busy (Self);
      declare
         Hold : Documents.Borrow (Self.Doc_Owner'Access);
         pragma Unreferenced (Hold);
      begin
         Adi.Widget.Render_Content (Widget (Self), Ctx, Area);
         if Adi.Build_Profile.Is_Development
           and then Self.Test_Fault = Drawing
           and then Self.Doc /= null and then not Self.Doc.Nodes.Is_Empty
         then
            raise Constraint_Error with "Html_View test fault";
         end if;
      exception
         --  What replaces it is laid out on the next frame.
         when E : others =>
            Fail (Self, Drawing, E);
      end;
      --  The scroll reset a drop made here is told by the next layout:
      --  observers do not run inside a render walk.
   end Render_Content;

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
        (if Self.Doc /= null and then Self.Doc.Cached_Content_W > 0.0
         then Self.Doc.Cached_Content_W else 320.0);
      H : constant Pixel_Type :=
        (if Self.Doc /= null and then Self.Doc.Cached_Content_H > 0.0
         then Self.Doc.Cached_Content_H else 120.0);
   begin
      return Outer_Size ((W, H), Main_Style);
   end Measure_Content;

   --  A details element opened or closed: the document is styled and laid
   --  out again.
   procedure Details_Changed (Self : in out Html_View) is
   begin
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Drop_Cascades (Self);
      Self.Doc.Cached_Content_W := 0.0;
      Self.Doc.Cached_Content_H := 0.0;
      Mark_Dirty (Self);
   end Details_Changed;

   --  Tab goes on from Node, which has the document's focus as State says.
   procedure Set_Focus_At (Self : in out Html_View; Node : Natural; State : Focus_State) is
   begin
      Self.Doc.Tab_From := Node;
      Self.Doc.Focus := State;
      Mark_Dirty (Self);
   end Set_Focus_At;

   overriding procedure On_Focus_Gained (Self : in out Html_View) is
   begin
      if Self.Doc /= null then
         Set_Focus_At (Self, Self.Doc.Tab_From, Self.Doc.Focus);
      end if;
   end On_Focus_Gained;

   overriding procedure On_Focus_Lost (Self : in out Html_View) renames On_Focus_Gained;

   --  Whether Node, a link or shown summary laid out, may have the focus:
   --  not under visibility: hidden, but at opacity: 0, which a sheet may
   --  give a link it shows once focused.
   function Takes_Focus (Self : Html_View; Node : Natural) return Boolean is
      P : Natural := Node;
   begin
      while P in 1 .. Natural (Self.Doc.Cascades.Length) and then Self.Doc.Cascades (P).Valid loop
         if Cascaded (Self, P, Prop_Visibility) = Valued then
            return Visibility_Of (Cascaded_Value (Self, P, Prop_Visibility)) = Visibility_Visible;
         end if;
         P := Self.Doc.Nodes (P).Parent;
      end loop;
      return Node /= 0;
   end Takes_Focus;

   --  The focused element's first fragment in the last layout, or 0.
   function Focused_Fragment (Self : Html_View) return Natural is
   begin
      if Self.Doc /= null and then Self.Doc.Focus /= Not_Focused then
         for I in 1 .. Natural (Self.Doc.Layout_Cache.Links.Length) loop
            if Self.Doc.Layout_Cache.Links (I).Node = Self.Doc.Tab_From then
               return (if Takes_Focus (Self, Self.Doc.Tab_From) then I else 0);
            end if;
         end loop;
      end if;
      return 0;
   end Focused_Fragment;

   --  Node's tabindex, 0 for none or no number.
   function Tab_Index (Self : Html_View; Node : Positive) return Integer is
      Value : Integer := 0;
   begin
      return
        (if Self.Doc.Nodes (Node).Kind = Element_Node
           and then Parse_Integer
             (Extract_Attribute (To_String (Self.Doc.Nodes (Node).Attrs.Raw_Attrs), "tabindex"),
              Value)
         then Value else 0);
   end Tab_Index;

   --  Node's place in HTML's sequential navigation order: by tabindex, a
   --  positive one first, then as the document has it. A summary made for
   --  a details element comes just after that.
   function Tab_Place (Self : Html_View; Node : Positive) return Long_Long_Integer is
      Index : constant Integer := Tab_Index (Self, Node);
   begin
      return Long_Long_Integer (if Index > 0 then Index else Integer'Last) * 2 ** 24
        + (if Node > Self.Doc.Source_Nodes
           then 2 * Long_Long_Integer (Self.Doc.Nodes (Node).Parent) + 1
           else 2 * Long_Long_Integer (Node));
   end Tab_Place;

   overriding function Tab_Within
     (Self : in out Html_View; Backward, Entering : Boolean) return Boolean
   is
      Next : Natural := 0;
      Last : Natural := 0;
      From, Best, Place : Long_Long_Integer;
   begin
      if Self.Doc = null then
         return False;
      end if;
      From :=
        (if Self.Doc.Tab_From /= 0 and then not (Entering and then Backward)
         then Tab_Place (Self, Self.Doc.Tab_From)
         elsif Backward then Long_Long_Integer'Last else 0);
      Best := (if Backward then 0 else Long_Long_Integer'Last);
      for F of Self.Doc.Layout_Cache.Links loop
         if F.Node /= Last and then Takes_Focus (Self, F.Node)
           and then Tab_Index (Self, F.Node) >= 0
         then
            Last := F.Node;
            Place := Tab_Place (Self, F.Node);
            if (if Backward then Place < From and then Place > Best
                else Place > From and then Place < Best)
            then
               Best := Place;
               Next := F.Node;
            end if;
         end if;
      end loop;
      if Next = 0 then
         Set_Focus_At (Self, 0, Not_Focused);
         return False;
      end if;
      Set_Focus_At (Self, Next, Focused_Visibly);
      Self.Doc.Focus_Due := True;
      Self.Scroll_Velocity_Y := 0.0;
      return True;
   end Tab_Within;

   function Scroll_To_Id (Self : in out Html_View; Id : String) return Boolean is
      Node   : Natural;
      Opened : Boolean := False;
   begin
      Refuse_If_Busy (Self);
      Node := (if Id = "" then 0 else Target_Node (Self, Id));
      if Node = 0 and then Id /= "" and then Lower (Id) /= "top" then
         return False;
      end if;
      --  A fling still running would carry the view on.
      Self.Scroll_Velocity_Y := 0.0;
      Self.Doc.Target := Node;
      --  A target that takes the focus gets it, shown if the last one's
      --  was (Selectors 4, 9.4).
      Set_Focus_At
        (Self, Node,
         (if Node = 0
            or else (Details_Of_Summary (Self, Node) = 0
                     and then (Self.Doc.Nodes (Node).Tag_Name /= "a"
                               or else Length (Self.Doc.Nodes (Node).Attrs.Href_Attr) = 0))
          then Not_Focused
          elsif Self.Doc.Focus = Focused_Visibly then Focused_Visibly
          else Focused));
      if Node = 0 then
         Set_Scroll_Offset_Y (Self, 0.0);
         return True;
      end if;
      Self.Doc.Target_Due := True;
      --  HTML's ancestor revealing: the details elements it is in, but
      --  for one whose shown summary holds it.
      while Self.Doc.Nodes (Node).Parent /= 0 loop
         declare
            Around : constant Positive := Self.Doc.Nodes (Node).Parent;
         begin
            if Self.Doc.Details.Contains (Around)
              and then Self.Doc.Details.Element (Around).Summary /= Node
              and then not Self.Doc.Details.Element (Around).Open
            then
               Self.Doc.Details.Reference (Around).Open := True;
               Opened := True;
            end if;
            Node := Around;
         end;
      end loop;
      if Opened then
         Details_Changed (Self);
      end if;
      Mark_Dirty (Self);
      return True;
   end Scroll_To_Id;

   --  Opens or closes the details element whose shown summary is
   --  Summary, which stays where it is.
   procedure Toggle_Summary (Self : in out Html_View; Summary : Positive) is
      Details : constant Natural := Details_Of_Summary (Self, Summary);
   begin
      if Details = 0 then
         return;
      end if;
      Self.Doc.Details.Reference (Details).Open := not Self.Doc.Details.Element (Details).Open;
      Self.Doc.Target := 0;
      Details_Changed (Self);
   end Toggle_Summary;

   --  The link or summary pressed is not activated by the release.
   procedure Cancel_Click (Self : in out Html_View) is
   begin
      Self.Doc.Pressed_Is_Link := False;
      Self.Doc.Pressed_Summary := 0;
      Self.Doc.Pressed_Href := Null_Unbounded_String;
      if Self.Doc.Active_Node /= 0 then
         Self.Doc.Active_Node := 0;
         Mark_Dirty (Self);
      end if;
   end Cancel_Click;

   --  A press the window let go of, as when another button goes down, has
   --  no release coming.
   procedure Drop_Lost_Gesture (Self : in out Html_View) is
   begin
      if not Has_State (Self, State_Pressed) then
         Self.Doc.Gesture := No_Gesture;
      end if;
   end Drop_Lost_Gesture;

   --  What the pointer is over, for :hover.
   procedure Follow_Hover (Self : in out Html_View; X, Y : Pixel_Type) is
      Href : constant String := Link_At (Self, X, Y);
      Node : constant Natural := Link_Node_At (Self, X, Y);
   begin
      if Href /= To_String (Self.Doc.Hovered_Href) then
         Self.Doc.Hovered_Href := To_Unbounded_String (Href);
         Mark_Dirty (Self);
      end if;
      if Node /= Self.Doc.Hovered_Node then
         Self.Doc.Hovered_Node := Node;
         Mark_Dirty (Self);
      end if;
   end Follow_Hover;

   --  How far below the view's content the pointer is, negative above it.
   function Pointer_Past (Self : Html_View) return Pixel_Type is
      Content : constant Rectangle :=
        Content_Box (Self.Geometry, Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all);
      Y       : Pixel_Type renames Self.Doc.Pointer_Y;
   begin
      return Pixel_Type'Min (0.0, Y - Content.Y)
        + Pixel_Type'Max (0.0, Y - (Content.Y + Content.Height));
   end Pointer_Past;

   --  The selection up to the pointer, or to what shows nearest it.
   procedure Select_To_Pointer (Self : in out Html_View) is
      Past : constant Pixel_Type := Pointer_Past (Self);
   begin
      Selection.Move_To
        (Self, Selection.Position_At (Self, Self.Doc.Pointer_X, Self.Doc.Pointer_Y - Past));
      if Past /= 0.0 and then Is_Scroll_Enabled_Y (Self) then
         Request_Tick (Self);
      end if;
   end Select_To_Pointer;

   overriding procedure On_Tick (Self : in out Html_View; DT : Duration) is
      --  Pixels a second for each the pointer is past the edge.
      Rate : constant := 10.0;
      Old  : Pixel_Type;
      Past : Pixel_Type;
   begin
      Tick_Scroll_Animations (Self, DT);
      if Self.Doc = null then
         return;
      end if;
      Drop_Lost_Gesture (Self);
      if Self.Doc.Gesture /= Drag_Selecting then
         return;
      end if;
      Past := Pointer_Past (Self);
      if Past /= 0.0 and then Is_Scroll_Enabled_Y (Self) then
         Old := Get_Scroll_Offset_Y (Self);
         Set_Scroll_Offset_Y (Self, Old + Past * Rate * Pixel_Type (DT));
         --  An observer of it may have set another document.
         if Get_Scroll_Offset_Y (Self) /= Old and then Self.Doc /= null
           and then Self.Doc.Gesture = Drag_Selecting
         then
            Select_To_Pointer (Self);
         end if;
      end if;
   end On_Tick;

   overriding procedure On_Mouse_Down
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button;
      Clicks : Natural := 1)
   is
      use Adi.SDL.Events;
      Href   : constant String := Link_At (Self, X, Y);
      Extend : constant Boolean := (SDL_GetModState and SDL_KMOD_SHIFT) /= 0;
      Place  : Text_Position;
   begin
      if Button /= Left_Button then
         return;
      end if;

      if Handle_Scroll_Mouse_Down (Self, X, Y, Button) or else Self.Doc = null then
         return;
      end if;

      if Href'Length > 0 then
         Self.Doc.Pressed_Is_Link := True;
         Self.Doc.Pressed_Href := To_Unbounded_String (Href);
      else
         Self.Doc.Pressed_Is_Link := False;
         Self.Doc.Pressed_Href := Null_Unbounded_String;
      end if;

      Self.Doc.Active_Node := Link_Node_At (Self, X, Y);
      Self.Doc.Pressed_Summary :=
        (if Href'Length = 0 and then Self.Doc.Active_Node /= 0
           and then Details_Of_Summary (Self, Self.Doc.Active_Node) /= 0
         then Self.Doc.Active_Node else 0);

      Place := Selection.Position_At (Self, X, Y);
      --  A link pressed before its document is laid out is the last one's.
      if Self.Doc.Layout_Key.Doc_Gen = Self.Doc_Generation then
         Set_Focus_At
           (Self,
            (if Self.Doc.Active_Node /= 0 then Self.Doc.Active_Node else Place.Node),
            (if Self.Doc.Active_Node /= 0 then Focused else Not_Focused));
      end if;

      if not Self.Selectable then
         return;
      end if;

      Self.Doc.Gesture := Press_Held;
      Self.Doc.Pointer_X := X;
      Self.Doc.Pointer_Y := Y;
      if Extend then
         Cancel_Click (Self);
      end if;
      if Clicks <= 1 then
         Selection.Move_To (Self, Place, Restart => not Extend);
      elsif Clicks = 2 then
         Selection.Select_Word (Self, X, Y);
      else
         Selection.Select_Block (Self, X, Y);
      end if;
   end On_Mouse_Down;

   overriding function Selects_Word_On_Long_Press (Self : Html_View) return Boolean is
     (Self.Selectable);

   overriding procedure On_Long_Press (Self : in out Html_View; X, Y : Pixel_Type) is
   begin
      On_Mouse_Down (Self, X, Y, Left_Button, Clicks => 2);
      if Self.Doc /= null then
         Cancel_Click (Self);
      end if;
   end On_Long_Press;

   overriding procedure On_Mouse_Move
     (Self : in out Html_View;
      X, Y : Pixel_Type)
   is
   begin
      Handle_Scroll_Mouse_Move (Self, X, Y);
      if Self.Doc = null then
         return;
      end if;

      Drop_Lost_Gesture (Self);
      if Self.Doc.Gesture = Press_Held
        and then Is_Drag (X - Self.Doc.Pointer_X, Y - Self.Doc.Pointer_Y)
      then
         Self.Doc.Gesture := Drag_Selecting;
         Cancel_Click (Self);
      end if;
      if Self.Doc.Gesture = Drag_Selecting then
         Self.Doc.Pointer_X := X;
         Self.Doc.Pointer_Y := Y;
         Select_To_Pointer (Self);
      else
         Follow_Hover (Self, X, Y);
      end if;
   end On_Mouse_Move;

   --  A link to Href followed: Link_Click emitted.
   procedure Activate_Link (Self : in out Html_View; Href : String) is
      H : constant Html_View_Handle := Try_As_Html_View (Get_Handle (Widget'Class (Self)));
      procedure Call (CB : Link_Click_Callback) is
      begin CB (H, Href); end Call;
      procedure Emit is new Link_Click_Signals.For_Each (Call);
   begin
      Emit (Self.Link_Click);
   end Activate_Link;

   overriding procedure On_Mouse_Up
     (Self   : in out Html_View;
      X, Y   : Pixel_Type;
      Button : Mouse_Button)
   is
      Href : constant String := Link_At (Self, X, Y);
   begin
      Handle_Scroll_Mouse_Up (Self, Button);
      if Self.Doc = null then
         return;
      end if;

      --  Any button's: the window sends no more moves after it.
      if Self.Doc.Gesture = Drag_Selecting then
         Self.Doc.Gesture := No_Gesture;
         Follow_Hover (Self, X, Y);
         Mark_Dirty (Self);
         return;
      end if;
      Self.Doc.Gesture := No_Gesture;

      if Button = Left_Button
        and then Self.Doc.Pressed_Is_Link
        and then Href'Length > 0
        and then Href = To_String (Self.Doc.Pressed_Href)
        and then Self.Link_Click.Subscriber_Count > 0
      then
         Activate_Link (Self, Href);
      elsif Button = Left_Button and then Self.Doc.Pressed_Is_Link then
         Adi.Log.Debug ("Html_View: link click did not resolve on mouse up");
      elsif Button = Left_Button and then Self.Doc.Pressed_Summary /= 0
        and then Href'Length = 0
        and then Link_Node_At (Self, X, Y) = Self.Doc.Pressed_Summary
      then
         Toggle_Summary (Self, Self.Doc.Pressed_Summary);
      end if;

      Cancel_Click (Self);
   end On_Mouse_Up;

   overriding function Takes_Key
     (Self     : Html_View;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod) return Boolean
   is
      use Adi.SDL.Events;
   begin
      if Scancode in SDL_SCANCODE_RETURN | SDL_SCANCODE_KP_ENTER | SDL_SCANCODE_SPACE then
         return (Key_Mod and (SDL_KMOD_CTRL or SDL_KMOD_ALT or SDL_KMOD_GUI)) = 0
           and then Focused_Fragment (Self) /= 0
           and then (Scancode /= SDL_SCANCODE_SPACE
                     or else Details_Of_Summary (Self, Self.Doc.Tab_From) /= 0);
      end if;
      return Self.Selectable
        and then (Key_Mod and SDL_KMOD_CTRL) /= 0
        and then (Scancode = SDL_SCANCODE_A or else Scancode = SDL_SCANCODE_C);
   end Takes_Key;

   overriding procedure On_Key_Down
     (Self     : in out Html_View;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
      use type Adi.SDL.Events.SDL_Scancode;
      H : constant Html_View_Handle := Try_As_Html_View (Get_Handle (Widget'Class (Self)));
   begin
      if not Takes_Key (Self, Scancode, Key_Mod) then
         return;
      elsif Scancode = Adi.SDL.Events.SDL_SCANCODE_A then
         Select_All (H);
      elsif Scancode /= Adi.SDL.Events.SDL_SCANCODE_C then
         if Repeat then
            null;
         elsif Details_Of_Summary (Self, Self.Doc.Tab_From) /= 0 then
            Toggle_Summary (Self, Self.Doc.Tab_From);
         else
            declare
               --  Copied: a callback may set another document.
               Href : constant String :=
                 To_String (Self.Doc.Layout_Cache.Links (Focused_Fragment (Self)).Href);
            begin
               Activate_Link (Self, Href);
            end;
         end if;
      else
         declare
            Text : constant String := Selected_Text (H);
         begin
            if Text'Length > 0 and then not Adi.OS.Set_Clipboard_Text (Text) then
               Adi.Log.Error ("Html_View: the selected text did not reach the clipboard");
            end if;
         end;
      end if;
   end On_Key_Down;

end Adi.Widget.Html_View;
