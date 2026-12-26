--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Ada.Unchecked_Deallocation;
with Adi.Bidi;
with Adi.Bidi.Algorithm;
with Adi.Line_Breaks;
with Adi.UTF8;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Images;      use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Layout_Boxes;   use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;

package body Adi.Widget.Html_View.Lines is

   --  How far past its line's end content may reach and still fit: the
   --  rounding of a width measured from another origin, as shrink-to-fit
   --  widths are, at the grain measures are kept at (Layout_Items).
   Fit_Slack : constant Pixel_Type := 1.0 / 64.0;

   --  The offsets of the closed ranges from S outward: what a link
   --  added after they closed must take on itself.
   procedure Closed_Offsets (C : Layout_Context; S : Natural; DX, DY : out Pixel_Type);

   --  Where the line being filled may start and must end: the block's
   --  edges, less the floats beside the line.
   procedure Line_Range (C : Layout_Context; Start, Stop : out Pixel_Type);

   function Line_End (C : Layout_Context) return Pixel_Type;

   function Current_Line_Width (C : Layout_Context) return Pixel_Type;

   --  A line nothing is on yet, beside floats leaving it too little
   --  room for its first content Need wide and Height high, goes down
   --  to where that fits, or below the floats; what is before the
   --  content on it, an indent or a box's start, goes along.
   --  Whether Make_Room could move the line: nothing on it, and floats
   --  narrowing it. Cheap, so a caller measures only when it is True.
   function Room_Wanted (C : Layout_Context) return Boolean;

   function Marker_Image_For
     (Kind : List_Style_Type_Kind) return Image_Handle;

   function Marker_Text_For
     (Style          : Resolved_Style;
      Ordered_Number : Integer) return String;

   procedure Sync_Line_Heights (C : Layout_Context);

   --  A run aligned to the line's top or bottom sits outside the
   --  baseline's metrics; the line is at least as tall as it.
   function Line_Edge_Aligned (C : Layout_Context; Style : Resolved_Style) return Boolean;

   --  A break before content that does not fit. A box whose content
   --  has not started yet goes to the next line whole, its start edge
   --  with it, rather than leaving that edge behind.
   procedure Wrap_Line (C : in out Layout_Context);

   procedure Emit_Box_Fragments (C : in out Layout_Context; Shift_X : Pixel_Type);

   --  The level Bidi_Store holds for byte Byte of node Node's text, its
   --  paragraph's level in Para; -1 when it holds none.
   function Stored_Level
     (C    : Layout_Context;
      Node : Natural; Byte : Positive; Para : out Bidi_Level) return Integer;

   procedure Add_Outside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style);

   procedure Shift_Line (C : in out Layout_Context; Delta_Y : Pixel_Type);

   --  The last thing on the line is an atomic inline.
   function After_Atomic (C : Layout_Context) return Boolean is
     (not C.Flow.Line_Runs.Is_Empty and then C.Flow.Line_Runs.Last_Element.Atomic);

   --  Moves an atomic inline's content with Run, its margin box, which
   --  its caller moves: by DX across and DY down.
   procedure Move_Atomic (C : in out Layout_Context; Run : Line_Run_Record; DX, DY : Pixel_Type);

   --  The innermost open box's entry in Flow.Line_Boxes, 0 for none.
   function Innermost_Box (C : Layout_Context) return Natural;

   function Add_Link_Fragment
     (C      : Layout_Context;
      Geom   : Rectangle;
      Href   : String;
      Hidden : Boolean) return Natural;

   --  Leading spaces a run draws on the far side of its glyphs, it
   --  being shaped against its line's direction: drawn that much
   --  over, they fall between it and the run before it.
   function Lead_Offset (C : Layout_Context; Text : String; Style : Resolved_Style) return Pixel_Type;

   --  The bytes of the newline at Text (I), 0 for none: CR LF is one, and
   --  so is a CR alone, as HTML reads them.
   function Newline_At (Text : String; I : Positive) return Natural is
     (case Text (I) is
         when ASCII.LF => 1,
         when ASCII.CR => (if I < Text'Last and then Text (I + 1) = ASCII.LF then 2 else 1),
         when others   => 0);

   --  Text of node Node, drawn in Style, is recorded: the source holds
   --  it, it is laid out to be drawn and it shows.
   function Is_Recorded
     (C : Layout_Context; Node : Natural; Style : Resolved_Style) return Boolean is
     (Node in 1 .. C.View.Doc.Source_Nodes and then C.Open_Trial = null
      and then not Is_Unseen (Style));

   --  The run of a piece of Length bytes from First in the text node
   --  laid out (Bidi_Source), after the space due (Flow.Space_At) if any;
   --  Length 0, of that space alone. 0 when it has none.
   function Record_Run
     (C      : in out Layout_Context;
      First  : Positive;
      Length : Natural;
      Style  : Resolved_Style) return Natural;
   --  The same for one no item draws.
   procedure Record_Undrawn
     (C : in out Layout_Context; First : Positive; Length : Natural; Style : Resolved_Style);

   --  A word that may break between its characters (CJK) as runs,
   --  each the longest that fits what is left of its line, cut where
   --  it may break: one run per line it takes, and its narrowest
   --  piece what a minimum it is measured for sees.
   procedure Add_Breakable_Word
     (C            : in out Layout_Context;
      Prefix, Word : String;
      Href         : String;
      Style        : Resolved_Style);

   --  An element the lookahead of Glued_Width is inside: its children,
   --  the style they take, the next of them, its end edges, and the one
   --  it is inside. Each on the heap where it was made, so that a style
   --  is read in place while further ones are made.
   type Glue_Frame;
   type Glue_Frame_Access is access Glue_Frame;
   type Glue_Frame is record
      Kids  : Kid_List;
      Style : Resolved_Style;
      Next  : Positive := 1;
      End_W : Pixel_Type := 0.0;
      Up    : Glue_Frame_Access;
   end record;

   procedure Free is new Ada.Unchecked_Deallocation (Glue_Frame, Glue_Frame_Access);

   --  The widths an inline box's start and end edges take on a line.
   procedure Inline_Edges
     (C : Layout_Context; Style : Resolved_Style; Start_W, End_W : out Pixel_Type);

   --  The width of the content glued to a break opportunity: Rest, the
   --  text in Style after Word, the word at the opportunity, then what
   --  follows Source, the text node holding it (0 for none), among the
   --  children of the elements on the path, up to the next place a line
   --  may break (CSS Text 3, 5): a space that wraps, where Line_Breaks
   --  breaks between the characters either side of an element's edge, a
   --  forced break, a block, an image or other atomic inline, the end of
   --  the block. Content out of flow takes none. Past Room, it stops
   --  there.
   function Glued_Width
     (C      : in out Layout_Context;
      Word   : String;
      Rest   : String;
      Style  : Resolved_Style;
      Source : Natural;
      Room   : Pixel_Type) return Pixel_Type
     with No_Inline;

   --  The word Text (Start .. Stop - 1), at a break opportunity, with
   --  what is glued to it, does not fit the rest of the line.
   function Glued_Overflows
     (C           : in out Layout_Context;
      Text        : String;
      Start, Stop : Positive;
      Style       : Resolved_Style) return Boolean
     with No_Inline;

   procedure Closed_Offsets (C : Layout_Context; S : Natural; DX, DY : out Pixel_Type) is
      Shifts : Shift_Vectors.Vector renames C.Shifts;
      K : Natural := S;
   begin
      DX := 0.0;
      DY := 0.0;
      while K /= 0 loop
         if Shifts (K).Closed then
            DX := DX + Shifts (K).DX;
            DY := DY + Shifts (K).DY;
         end if;
         K := Shifts (K).Parent;
      end loop;
   end Closed_Offsets;

   function Pending_Margin (C : Layout_Context) return Pixel_Type is (C.Flow.Pending_Pos + C.Flow.Pending_Neg);

   function Pending_With (C : Layout_Context; M : Pixel_Type) return Pixel_Type is
     (Pixel_Type'Max (C.Flow.Pending_Pos, M) + Pixel_Type'Min (C.Flow.Pending_Neg, M));

   procedure Collapse_Into (C : in out Layout_Context; M : Pixel_Type) is
      Flow : Flow_State renames C.Flow;
   begin
      Flow.Pending_Pos := Pixel_Type'Max (Flow.Pending_Pos, M);
      Flow.Pending_Neg := Pixel_Type'Min (Flow.Pending_Neg, M);
   end Collapse_Into;

   procedure Set_Pending (C : in out Layout_Context; M : Pixel_Type) is
      Flow : Flow_State renames C.Flow;
   begin
      Flow.Pending_Pos := Pixel_Type'Max (0.0, M);
      Flow.Pending_Neg := Pixel_Type'Min (0.0, M);
   end Set_Pending;

   function Line_Top (C : Layout_Context) return Pixel_Type is (C.Flow.Y + Pending_Margin (C));

   procedure Line_Range (C : Layout_Context; Start, Stop : out Pixel_Type) is
      Flow : Flow_State renames C.Flow;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
   begin
      if Adi.HTML_Floats.Is_Empty (Flow.Floats) then
         Start := Block_Left;
         Stop := Block_Right;
      else
         Adi.HTML_Floats.Free_Range
           (Flow.Floats, Line_Top (C), Current_Line_H, Block_Left, Block_Right, Start, Stop,
            C.View.all.Doc.Float_Steps);
      end if;
   end Line_Range;

   function Line_Start (C : Layout_Context) return Pixel_Type is
      Start, Stop : Pixel_Type;
   begin
      Line_Range (C, Start, Stop);
      return Start;
   end Line_Start;

   function Line_End (C : Layout_Context) return Pixel_Type is
      Start, Stop : Pixel_Type;
   begin
      Line_Range (C, Start, Stop);
      return Stop;
   end Line_End;

   function Current_Line_Width (C : Layout_Context) return Pixel_Type is
   begin
      return Pixel_Type'Max (0.0, Line_End (C) - Line_Start (C));
   end Current_Line_Width;

   function Has_Line_Content (C : Layout_Context) return Boolean is
      X : Pixel_Type renames C.Flow.X;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
   begin
      return X > Line_Start (C) or else Natural (Line_Runs.Length) > 0;
   end Has_Line_Content;

   function Room_Wanted (C : Layout_Context) return Boolean is
     (Natural (C.Flow.Line_Runs.Length) = 0
      and then not Adi.HTML_Floats.Is_Empty (C.Flow.Floats)
      and then Current_Line_Width (C) < Block_Width (C));

   procedure Make_Room (C : in out Layout_Context; Need, Height : Pixel_Type) is
      Flow : Flow_State renames C.Flow;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Block_Right : Pixel_Type renames C.Flow.Block_Right;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Old_Start : constant Pixel_Type := Line_Start (C);
      New_Y, Start, Stop : Pixel_Type;
   begin
      if not Room_Wanted (C) or else X + Need <= Line_End (C) + Fit_Slack then
         return;
      end if;
      Adi.HTML_Floats.Fit
        (Flow.Floats, Need + (X - Old_Start), Pixel_Type'Max (Height, Current_Line_H), Line_Top (C),
         Block_Left, Block_Right, New_Y, Start, Stop, C.View.all.Doc.Float_Steps);
      if New_Y > Line_Top (C) then
         Y := New_Y - Pending_Margin (C);
         declare
            Shift : constant Pixel_Type := Line_Start (C) - Old_Start;
         begin
            X := X + Shift;
            --  A box already open on the line starts where it now is.
            for B of Flow.Open_Boxes loop
               if B.Frag_X >= 0.0 then
                  B.Frag_X := B.Frag_X + Shift;
               end if;
            end loop;
         end;
      end if;
   end Make_Room;

   function Marker_Image_For
     (Kind : List_Style_Type_Kind) return Image_Handle
   is
   begin
      Ensure_Marker_Images;
      case Kind is
         when List_Style_Disc   =>
            return Adi.Image.To_Handle (Disc_Marker);
         when List_Style_Circle =>
            return Adi.Image.To_Handle (Circle_Marker);
         when List_Style_Square =>
            return Adi.Image.To_Handle (Square_Marker);
         when others            => return Adi.Image.Null_Image_Handle;
      end case;
   end Marker_Image_For;

   function Marker_Text_For
     (Style          : Resolved_Style;
      Ordered_Number : Integer) return String
   is
   begin
      case Style.List_Style_Type.Kind is
         --  In rtl the full stop goes left of the number, where the
         --  bidi algorithm puts it.
         when List_Style_Decimal =>
            return (if Style.Direction = Dir_RTL
                    then "." & Trimmed (Integer'Image (Ordered_Number))
                    else Trimmed (Integer'Image (Ordered_Number)) & ".");
         when List_Style_Custom_String =>
            return Text_Of (Style.List_Style_Type.Marker);
         when others =>
            return "";
      end case;
   end Marker_Text_For;

   procedure Resolve_List_Marker
     (C              : Layout_Context;
      Style          : Resolved_Style;
      Ordered_Number : Integer;
      Marker         : out List_Marker_Run;
      Marker_Width   : out Pixel_Type;
      Marker_Height  : out Pixel_Type)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
   begin
      Marker := (Kind => No_Marker);
      Marker_Width := 0.0;
      Marker_Height := 0.0;

      --  list-style-image takes precedence
      if Style.List_Style_Image.Kind = List_Image_URL then
         declare
            URI : constant String := Text_Of (Style.List_Style_Image.URI);
            Img : constant Adi.Image.Image_Handle := Resolve_Image (Self, URI);
            W   : Pixel_Type := 0.0;
            H   : Pixel_Type := 0.0;
            Target_H : constant Pixel_Type := Pixel_Type'Max
              (4.0,
              Measure_Line_Height
                 (Style,
                  Self.Content_Scale,
                  Root_Font_Px,
                  Content.Width,
                  Content.Height) * 0.72);
         begin
            if Adi.Image.Is_Valid (Img) then
               Adi.Image.Get_Size (Img, W, H);
               if H > 0.0 then
                  Marker_Height := Target_H;
                  Marker_Width := Pixel_Type'Max (1.0, Target_H * (W / H));
                  Marker := (Kind => Image_Marker,
                             Img  => Img);
                  return;
               end if;
            end if;
         end;
      end if;

      --  SVG image markers for disc/circle/square
      case Style.List_Style_Type.Kind is
         when List_Style_Disc | List_Style_Circle | List_Style_Square =>
            declare
               Img : constant Image_Handle :=
                 Marker_Image_For (Style.List_Style_Type.Kind);
               Target_H : constant Pixel_Type := Pixel_Type'Max
                 (4.0,
                  Measure_Line_Height
                    (Style,
                     Self.Content_Scale,
                     Root_Font_Px,
                     Content.Width,
                     Content.Height) * 0.55);
            begin
               if Img /= Adi.Image.Null_Image_Handle then
                  Marker_Height := Target_H;
                  Marker_Width := Target_H;
                  Marker := (Kind => Image_Marker,
                             Img  => Img);
                  return;
               end if;
            end;
         when others =>
            null;
      end case;

      --  Text markers (decimal, custom)
      declare
         Marker_Text : constant String :=
           Marker_Text_For (Style, Ordered_Number);
         Marker_Size : Size_2D;
      begin
         if Marker_Text'Length = 0 then
            return;
         end if;

         Marker_Size :=
           Measure_Text
             (C.View.all.Doc.all, Style,
              Marker_Text,
              Self.Content_Scale,
              Root_Font_Px,
              Content.Width,
              Content.Height);
         Marker_Width := Pixel_Type'Max (1.0, Marker_Size.Width);
         Marker_Height := Pixel_Type'Max
           (1.0,
            Measure_Line_Height
              (Style,
               Self.Content_Scale,
               Root_Font_Px,
               Content.Width,
               Content.Height));
         Marker := (Kind => Text_Marker,
                    Text => To_Unbounded_String (Marker_Text));
      end;
   end Resolve_List_Marker;

   procedure Resolve_Summary_Marker
     (C                : Layout_Context;
      Summary, Details : Positive;
      Style            : Resolved_Style;
      Marker           : out List_Marker_Run;
      Marker_Width     : out Pixel_Type;
      Marker_Height    : out Pixel_Type;
      Outside          : out Boolean)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Own_Type, Own_Position : Boolean;
   begin
      Ensure_Cascade (Self, Summary);
      Own_Type := Cascaded (Self, Summary, Prop_List_Style_Type) /= Absent
        or else Cascaded (Self, Summary, Prop_List_Style_Image) /= Absent;
      Own_Position := Cascaded (Self, Summary, Prop_List_Style_Position) /= Absent;
      Outside := Own_Position and then Style.List_Style_Position = List_Outside;
      if Own_Type then
         Resolve_List_Marker (C, Style, 0, Marker, Marker_Width, Marker_Height);
         return;
      end if;
      Ensure_Marker_Images;
      Marker_Height := Pixel_Type'Max
        (4.0,
         Measure_Line_Height
           (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height)
         * 0.55);
      Marker_Width := Marker_Height;
      Marker := (Kind => Image_Marker,
                 Img  => Adi.Image.To_Handle
                           (if Self.Doc.Details.Element (Details).Open then Open_Marker
                            else Closed_Marker));
   end Resolve_Summary_Marker;

   procedure Sync_Line_Heights (C : Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
   begin
      for Run of Line_Runs loop
         declare
            Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
         begin
            --  Images are replaced content: they render at their used
            --  size (explicit CSS box or intrinsic dimensions) and are
            --  never stretched to the line box — standard CSS
            --  behavior. Only text runs take the line-box height;
            --  their geometry is the line box (selection/backgrounds)
            --  and the glyphs are unaffected by it.
            if Item_Ref.Kind /= Image_Item and then not Run.Atomic then
               Item_Ref.Geometry.Height := Pixel_Type'Max (Item_Ref.Geometry.Height, Current_Line_H);
            end if;
         end;
      end loop;
   end Sync_Line_Heights;

   procedure Clear_Line_Boxes (C : in out Layout_Context) is
      Flow : Flow_State renames C.Flow;
   begin
      for B of Flow.Open_Boxes loop
         B.Line_Box := 0;
         B.Slot_Level := -1;
      end loop;
      Flow.Line_Boxes.Clear;
      Flow.Line_Slots.Clear;
      Flow.Line_Marks.Clear;
      Flow.Line_Seq := 0;
   end Clear_Line_Boxes;

   procedure Finalize_Line (C : in out Layout_Context) is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Align : Text_Align_Value renames C.Flow.Current_Line_Align;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Used_Width : Pixel_Type := Pixel_Type'Max (0.0, X - Line_Start (C));
      Available_Width : constant Pixel_Type := Current_Line_Width (C);
      Shift_X : Pixel_Type := 0.0;
      --  How far an outside marker moves: with the line's start edge.
      Marker_Shift : Pixel_Type := 0.0;

      --  An rtl line is laid out from the left and mirrored within the
      --  width it takes, its markers aside: its first run ends up
      --  rightmost, and an inline box's first fragment holds its
      --  right edge.
      procedure Mirror_Line is
         Sum : constant Pixel_Type := 2.0 * Line_Start (C) + Used_Width;
      begin
         for Run of Line_Runs loop
            if not Run.Marker then
               declare
                  It : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
                  Old_X : constant Pixel_Type := It.Geometry.X;
               begin
                  It.Geometry.X := Sum - It.Geometry.X - It.Geometry.Width;
                  Move_Atomic (C, Run, It.Geometry.X - Old_X, 0.0);
               end;
               if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
                  declare
                     Link_Ref : Link_Fragment renames
                       Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
                  begin
                     Link_Ref.Geometry.X :=
                       Sum - Link_Ref.Geometry.X - Link_Ref.Geometry.Width;
                  end;
               end if;
            end if;
         end loop;
         for F of Flow.Line_Fragments loop
            declare
               X1   : constant Pixel_Type := F.X1;
               Left : constant Boolean := F.Has_Left;
            begin
               F.X1 := Sum - F.X2;
               F.X2 := Sum - X1;
               F.Has_Left := F.Has_Right;
               F.Has_Right := Left;
            end;
         end loop;
      end Mirror_Line;

      --  The line in visual order (UAX #9 L1, L2) from Line_Start: its
      --  runs by their levels, white space at its end at the
      --  paragraph's; each box broken into the fragments its content
      --  makes there, its edges assigned in visual order (CSS Writing
      --  Modes 3, 2.4.5 Reordering-induced Box Fragmentation): by its
      --  parent's direction, its start edges on the outermost fragment
      --  of its first line, its end edges on that of its last.
      procedure Reorder_Line is
         Boxes  : Line_Box_Vectors.Vector renames Flow.Line_Boxes;
         NB     : constant Natural := Natural (Boxes.Length);
         Atoms  : Line_Atom_Vectors.Vector;
         Walk   : Box_Walk_Vectors.Vector;
         Extras : Node_Index_Vectors.Vector;
         Stack  : Node_Index_Vectors.Vector;
         Path   : Node_Index_Vectors.Vector;
         Cursor : Pixel_Type := Line_Start (C);

         function All_Spaces (It : Item) return Boolean is
            T : constant String := To_String (It.Text_Content);
         begin
            return It.Kind = Text_Item
              and then (for all C of T => C = ' ' or else C = ASCII.HT);
         end All_Spaces;

         function Left_Edge (E : Positive) return Boolean is
           (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_End else Boxes (E).Has_Start);
         function Right_Edge (E : Positive) return Boolean is
           (if Boxes (E).Box.Parent_RTL then Boxes (E).Has_Start else Boxes (E).Has_End);

         procedure Open_Fragment (E : Positive; P : Positive) is
            B : Inline_Box renames Boxes (E).Box;
            W : Box_Walk renames Walk.Reference (E).Element.all;
         begin
            W.Has_Left := P = W.Min_P and then Left_Edge (E);
            if W.Has_Left then
               Cursor := Cursor + B.Margin.Left;
               W.X1 := Cursor;
               Cursor := Cursor + B.Border.Left + B.Padding.Left;
            else
               W.X1 := Cursor;
            end if;
            W.Open := True;
         end Open_Fragment;

         --  The next item E kept, 0 when none is left.
         function Next_Slot (E : Positive) return Natural is
            W : Box_Walk renames Walk.Reference (E).Element.all;
         begin
            if not W.Primary_Used and then Boxes (E).Primary /= 0 then
               W.Primary_Used := True;
               return Boxes (E).Primary;
            elsif W.Extra_Used < W.Extra_Count then
               W.Extra_Used := W.Extra_Used + 1;
               return Flow.Line_Slots (Extras (W.Extra_First + W.Extra_Used)).Slot;
            end if;
            return 0;
         end Next_Slot;

         procedure Close_Fragment (E : Positive; P : Natural) with No_Inline is
            B         : Inline_Box := Boxes (E).Box;
            Has_Right : constant Boolean := P = Walk (E).Max_P and then Right_Edge (E);
            X2        : Pixel_Type;
            Slot      : Natural := 0;
         begin
            if Has_Right then
               Cursor := Cursor + B.Padding.Right + B.Border.Right;
            end if;
            X2 := Cursor;
            if Has_Right then
               Cursor := Cursor + B.Margin.Right;
            end if;
            Walk.Reference (E).Open := False;
            if B.Drawn then
               Slot := Next_Slot (E);
               if Slot = 0 then
                  B.Drawn := False;
                  Self.Stats.Bidi_Undrawn := Self.Stats.Bidi_Undrawn + 1;
               end if;
            end if;
            if B.Drawn or else Length (B.Href) > 0 or else B.Toggles then
               Flow.Line_Fragments.Append
                 (Box_Fragment'(Box => B, Slot => Slot, X1 => Walk (E).X1, X2 => X2,
                                Has_Left => Walk (E).Has_Left, Has_Right => Has_Right));
            end if;
         end Close_Fragment;
         --  Kept items no fragment took draw nothing.
         procedure Blank_Spares with No_Inline is
            Blank : Resolved_Handle := Default_Handle;
            Have_Blank : Boolean := False;
         begin
            for E in 1 .. NB loop
               declare
                  Spare : Natural := Next_Slot (E);
               begin
                  while Spare /= 0 loop
                     if not Have_Blank then
                        Blank := Intern (Resolved_Style'(others => <>));
                        Have_Blank := True;
                     end if;
                     declare
                        It : Item := Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0);
                     begin
                        It.Has_Style_Override := True;
                        It.Style_Override := Blank;
                        Result.Items.Replace_Element (Spare, It);
                     end;
                     Spare := Next_Slot (E);
                  end loop;
               end;
            end loop;
         end Blank_Spares;
         --  An empty box takes the level of the nearest atom inside the
         --  box around it, so that it does not split that box; with
         --  none, the level before it stands.
         procedure Level_Empty_Boxes with No_Inline is
         begin
            for K in 1 .. Natural (Atoms.Length) loop
               if Atoms (K).Run = 0 and then Atoms (K).Box /= 0
                 and then Boxes (Atoms (K).Box).Parent /= 0
               then
                  declare
                     Around : constant Positive := Boxes (Atoms (K).Box).Parent;

                     --  The nearest atom from K by Step that is not a mark,
                     --  0 for none.
                     function Neighbour (Step : Integer) return Natural is
                        J : Integer := K + Step;
                     begin
                        while J in 1 .. Natural (Atoms.Length) loop
                           if Atoms (J).Run /= 0 or else Atoms (J).Box /= 0 then
                              return J;
                           end if;
                           J := J + Step;
                        end loop;
                        return 0;
                     end Neighbour;

                     function Inside (J : Natural) return Boolean is
                        E : Natural := (if J = 0 then 0 else Atoms (J).Box);
                     begin
                        while E /= 0 loop
                           if E = Around then
                              return True;
                           end if;
                           E := Boxes (E).Parent;
                        end loop;
                        return False;
                     end Inside;

                     Before : constant Natural := Neighbour (-1);
                     After  : constant Natural := Neighbour (1);
                  begin
                     if Inside (Before) then
                        Atoms.Reference (K).Level := Atoms (Before).Level;
                     elsif Inside (After) then
                        Atoms.Reference (K).Level := Atoms (After).Level;
                     end if;
                  end;
               end if;
            end loop;
         end Level_Empty_Boxes;

         --  The atoms placed in visual order, and the fragments of the
         --  boxes around them.
         procedure Place_Atoms with No_Inline is
         begin
            declare
               N_Atoms : constant Positive := Natural (Atoms.Length);
               Levels_H : Adi.Bidi.Algorithm.Level_Arrays.Holder (1, N_Atoms);
               Levels   : Adi.Bidi.Algorithm.Level_Array renames Levels_H.Data.all;
               Order_H  : Adi.Bidi.Algorithm.Index_Arrays.Holder (1, N_Atoms);
               Order    : Adi.Bidi.Algorithm.Index_Array renames Order_H.Data.all;
               --  The last run placed, and the last empty box.
               Last_Placed : Natural := 0;
               Last_Empty  : Natural := 0;
               --  The fragments of boxes holding no runs open, innermost
               --  last.
               Empty_Stack : Node_Index_Vectors.Vector;

               procedure Close_Empty (At_P : Natural) is
               begin
                  while not Empty_Stack.Is_Empty loop
                     Close_Fragment (Empty_Stack.Last_Element, At_P);
                     Empty_Stack.Delete_Last;
                  end loop;
               end Close_Empty;
            begin
               for K in 1 .. N_Atoms loop
                  Levels (K) := Atoms (K).Level;
               end loop;
               Adi.Bidi.Algorithm.Visual_Order (Levels, Order);

               --  Each box's first and last visual place, its inner boxes'
               --  counted in (they come after it): of its runs when it has
               --  any, else of its empty boxes. An empty box takes no part
               --  in the fragments of a box around it that holds runs.
               for P in 1 .. N_Atoms loop
                  declare
                     A : constant Line_Atom := Atoms (Order (P));
                  begin
                     if A.Box /= 0 then
                        declare
                           W : Box_Walk renames Walk.Reference (A.Box).Element.all;
                        begin
                           if A.Run /= 0 then
                              W.Run_Min := Natural'Min (W.Run_Min, P);
                              W.Run_Max := Natural'Max (W.Run_Max, P);
                           end if;
                           W.Min_P := Natural'Min (W.Min_P, P);
                           W.Max_P := Natural'Max (W.Max_P, P);
                        end;
                     end if;
                  end;
               end loop;
               for E in reverse 1 .. NB loop
                  if Boxes (E).Parent /= 0 then
                     declare
                        W : Box_Walk renames Walk.Reference (Boxes (E).Parent).Element.all;
                     begin
                        W.Run_Min := Natural'Min (W.Run_Min, Walk (E).Run_Min);
                        W.Run_Max := Natural'Max (W.Run_Max, Walk (E).Run_Max);
                        W.Min_P := Natural'Min (W.Min_P, Walk (E).Min_P);
                        W.Max_P := Natural'Max (W.Max_P, Walk (E).Max_P);
                     end;
                  end if;
               end loop;
               for E in 1 .. NB loop
                  if Walk (E).Run_Max > 0 then
                     Walk.Reference (E).Min_P := Walk (E).Run_Min;
                     Walk.Reference (E).Max_P := Walk (E).Run_Max;
                  end if;
               end loop;

               for P in 1 .. N_Atoms loop
                  declare
                     A : constant Line_Atom := Atoms (Order (P));
                     E : Natural := A.Box;
                  begin
                     --  A mark has no width and no box: fragments go on
                     --  over it.
                     if A.Run /= 0 then
                        Close_Empty (Last_Empty);
                        Path.Clear;
                        while E /= 0 and then not Walk (E).Open loop
                           Path.Append (E);
                           E := Boxes (E).Parent;
                        end loop;
                        while not Stack.Is_Empty and then Stack.Last_Element /= E loop
                           Close_Fragment (Stack.Last_Element, Last_Placed);
                           Stack.Delete_Last;
                        end loop;
                        for K in reverse 1 .. Natural (Path.Length) loop
                           Open_Fragment (Path (K), P);
                           Stack.Append (Path (K));
                        end loop;
                        declare
                           Run : constant Line_Run_Record := Line_Runs (A.Run);
                           --  A gap is on the run's end side.
                           Item_X : constant Pixel_Type :=
                             (if A.Level mod 2 = 1 then Cursor + A.Gap else Cursor);
                           Old_X : constant Pixel_Type :=
                             Result.Items (Run.Item_Index).Geometry.X;
                        begin
                           Result.Items.Reference (Run.Item_Index).Geometry.X := Item_X;
                           Move_Atomic (C, Run, Item_X - Old_X, 0.0);
                           if Run.Link_Index > 0
                             and then Run.Link_Index <= Natural (Result.Links.Length)
                           then
                              Result.Links.Reference (Run.Link_Index).Geometry.X := Item_X;
                           end if;
                        end;
                        Cursor := Cursor + A.Width;
                        Last_Placed := P;
                     elsif A.Box /= 0 then
                        --  An empty box opens its own fragment and those
                        --  of the boxes around it that hold no runs, beside
                        --  the fragments open around it.
                        Path.Clear;
                        while E /= 0 and then Walk (E).Run_Max = 0 loop
                           Path.Append (E);
                           E := Boxes (E).Parent;
                        end loop;
                        while not Empty_Stack.Is_Empty
                          and then not Path.Contains (Empty_Stack.Last_Element)
                        loop
                           Close_Fragment (Empty_Stack.Last_Element, Last_Empty);
                           Empty_Stack.Delete_Last;
                        end loop;
                        for K in reverse 1 .. Natural (Path.Length) loop
                           if not Walk (Path (K)).Open then
                              Open_Fragment (Path (K), P);
                              Empty_Stack.Append (Path (K));
                           end if;
                        end loop;
                        Last_Empty := P;
                     end if;
                  end;
               end loop;
               Close_Empty (Last_Empty);
               while not Stack.Is_Empty loop
                  Close_Fragment (Stack.Last_Element, Last_Placed);
                  Stack.Delete_Last;
               end loop;
            end;
         end Place_Atoms;

      begin
         Flow.Line_Fragments.Clear;
         Walk.Set_Length (Ada.Containers.Count_Type (NB));
         for E in 1 .. NB loop
            Walk.Replace_Element (E, (others => <>));
         end loop;
         for R of Line_Runs loop
            if not R.Marker and then R.Box /= 0 then
               Walk.Reference (R.Box).Own := Walk (R.Box).Own + 1;
            end if;
         end loop;
         for E in 1 .. NB loop
            if Boxes (E).Parent /= 0 then
               Walk.Reference (Boxes (E).Parent).Kids := Walk (Boxes (E).Parent).Kids + 1;
            end if;
         end loop;

         --  The atoms in logical order: a box with nothing in it on the
         --  line stands where it joined it, and the marks where they
         --  were made, in the order both came.
         declare
            Marks    : Line_Mark_Vectors.Vector renames Flow.Line_Marks;
            Next_Box : Positive := 1;
            Next_Mark : Positive := 1;

            procedure Add_Empty_Boxes (Upto : Natural) is
            begin
               loop
                  declare
                     Box_Due  : constant Boolean :=
                       Next_Box <= NB and then Boxes (Next_Box).Run_Pos <= Upto;
                     Mark_Due : constant Boolean :=
                       Next_Mark <= Natural (Marks.Length)
                       and then Marks (Next_Mark).Run_Pos <= Upto;
                  begin
                     exit when not Box_Due and then not Mark_Due;
                     if Mark_Due
                       and then (not Box_Due or else Marks (Next_Mark).Seq < Boxes (Next_Box).Seq)
                     then
                        Atoms.Append
                          (Line_Atom'(Run => 0, Box => 0, Width => 0.0,
                                      Level => Marks (Next_Mark).Level, Gap => 0.0));
                        Next_Mark := Next_Mark + 1;
                     else
                        if Walk (Next_Box).Own = 0 and then Walk (Next_Box).Kids = 0 then
                           Atoms.Append
                             (Line_Atom'(Run   => 0,
                                         Box   => Next_Box,
                                         Width => 0.0,
                                         Level => (if Atoms.Is_Empty then Flow.Bidi_Para
                                                   else Atoms.Last_Element.Level),
                                         Gap   => 0.0));
                        end if;
                        Next_Box := Next_Box + 1;
                     end if;
                  end;
               end loop;
            end Add_Empty_Boxes;
         begin
            for K in 1 .. Natural (Line_Runs.Length) loop
               Add_Empty_Boxes (K - 1);
               if not Line_Runs (K).Marker then
                  Atoms.Append
                    (Line_Atom'(Run   => K,
                                Box   => Line_Runs (K).Box,
                                Width => Result.Items (Line_Runs (K).Item_Index).Geometry.Width
                                         + Line_Runs (K).Gap,
                                Level => Line_Runs (K).Level,
                                Gap   => Line_Runs (K).Gap));
               end if;
            end loop;
            Add_Empty_Boxes (Natural'Last);
         end;
         if Atoms.Is_Empty then
            return;
         end if;

         Level_Empty_Boxes;

         --  L1: white space at the line's end, and the isolate controls
         --  among it. An empty box is no character, and white space in
         --  a box keeps its level: drawing nothing, it would only split
         --  the box.
         for K in reverse 1 .. Natural (Atoms.Length) loop
            if Atoms (K).Box /= 0 then
               exit when Atoms (K).Run /= 0
                 and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
            else
               exit when Atoms (K).Run /= 0
                 and then not All_Spaces (Result.Items (Line_Runs (Atoms (K).Run).Item_Index));
               Atoms.Reference (K).Level := Flow.Bidi_Para;
            end if;
         end loop;

         --  The items each box kept past its first, grouped by box.
         declare
            Fill : Natural := 0;
         begin
            for S of Flow.Line_Slots loop
               Walk.Reference (S.Owner).Extra_Count := Walk (S.Owner).Extra_Count + 1;
            end loop;
            for E in 1 .. NB loop
               Walk.Reference (E).Extra_First := Fill;
               Fill := Fill + Walk (E).Extra_Count;
            end loop;
            Extras.Set_Length (Ada.Containers.Count_Type (Fill));
            for E in 1 .. NB loop
               Walk.Reference (E).Extra_Used := 0;
            end loop;
            for K in 1 .. Natural (Flow.Line_Slots.Length) loop
               declare
                  W : Box_Walk renames Walk.Reference (Flow.Line_Slots (K).Owner).Element.all;
               begin
                  W.Extra_Used := W.Extra_Used + 1;
                  Extras.Replace_Element (W.Extra_First + W.Extra_Used, K);
               end;
            end loop;
            for E in 1 .. NB loop
               Walk.Reference (E).Extra_Used := 0;
            end loop;
         end;

         Place_Atoms;

         Blank_Spares;

         Used_Width := Pixel_Type'Max (0.0, Cursor - Line_Start (C));
         X := Line_Start (C) + Used_Width;
      end Reorder_Line;
   begin
      Sync_Line_Heights (C);

      --  Runs aligned to the line's top or bottom, now that its height
      --  is known.
      for Run of Line_Runs loop
         if Run.Align in VA_Top | VA_Bottom then
            declare
               It  : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
               Off : constant Pixel_Type :=
                 (if Run.Align = VA_Top then 0.0 else Current_Line_H - Run.Height);
            begin
               if It.Kind = Text_Item then
                  It.Text_Offset_Y := Off;
               else
                  Move_Atomic (C, Run, 0.0, Y + Off - It.Geometry.Y);
                  It.Geometry.Y := Y + Off;
                  if Run.Link_Index > 0 then
                     Result.Links.Reference (Run.Link_Index).Geometry.Y := Y + Off;
                  end if;
               end if;
            end;
         end if;
      end loop;

      --  On a reordered line, an open box with nothing in it yet but
      --  its start edges stands where it opened.
      if Flow.Bidi_Block then
         for I in 1 .. Natural (Flow.Open_Boxes.Length) loop
            if Flow.Open_Boxes (I).Frag_X >= 0.0 and then not Flow.Open_Boxes (I).Carry then
               Join_Line (C, I);
            end if;
         end loop;
      end if;

      --  An open box's fragment on this line runs to its end.
      for B of Flow.Open_Boxes loop
         if B.Frag_X >= 0.0 and then not B.Carry then
            Flow.Line_Fragments.Append
              (Box_Fragment'(Box => B, Slot => B.Slot, X1 => B.Frag_X, X2 => X,
                             Has_Left => B.First, Has_Right => False));
            B.First := False;
            B.Frag_X := -1.0;
            B.Slot := 0;
         end if;
      end loop;

      if Flow.Bidi_Block then
         Reorder_Line;
      elsif Current_Line_RTL then
         Mirror_Line;
      end if;
      Clear_Line_Boxes (C);

      if Natural (Line_Runs.Length) = 0 then
         Emit_Box_Fragments (C, 0.0);
         return;
      end if;

      Flow.Last_Base := Y + C.Flow.Current_Line_Ascent;
      if not Flow.Has_Base then
         Flow.First_Base := Flow.Last_Base;
         Flow.Has_Base := True;
      end if;

      Flow.Extent := Pixel_Type'Max (Flow.Extent, X + Flow.Right_Inset);

      --  start and end by the line's direction; justify, not
      --  implemented, as start.
      case Adi.Bidi.Physical_Align
             (Current_Line_Align, (if Current_Line_RTL then Dir_RTL else Dir_LTR))
      is
         when Text_Center =>
            if Used_Width < Available_Width then
               Shift_X := (Available_Width - Used_Width) / 2.0;
            end if;
         when Text_Right =>
            if Used_Width < Available_Width then
               Shift_X := Available_Width - Used_Width;
            end if;
         when Text_Justify | Text_Start | Text_End =>
            if Current_Line_RTL and then Used_Width < Available_Width then
               Shift_X := Available_Width - Used_Width;
            end if;
         when Text_Left =>
            null;
      end case;
      Marker_Shift :=
        (if Current_Line_RTL and then Used_Width < Available_Width
         then Shift_X - (Available_Width - Used_Width) else Shift_X);

      for Run of Line_Runs loop
         declare
            Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
            Shift : constant Pixel_Type := (if Run.Marker then Marker_Shift else Shift_X);
         begin
            Item_Ref.Geometry.X := Item_Ref.Geometry.X + Shift;
            if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
               declare
                  Link_Ref : Link_Fragment renames
                    Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
               begin
                  Link_Ref.Geometry.X := Link_Ref.Geometry.X + Shift;
               end;
            end if;
            Move_Atomic (C, Run, Shift, 0.0);
         end;
      end loop;

      Emit_Box_Fragments (C, Shift_X);
   end Finalize_Line;

   procedure Join_Line (C : in out Layout_Context; Upto : Natural) is
      Flow : Flow_State renames C.Flow;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Parent : Natural := 0;
   begin
      for I in 1 .. Upto loop
         declare
            B : Inline_Box renames Flow.Open_Boxes.Reference (I).Element.all;
         begin
            if B.Line_Box = 0 then
               Flow.Line_Boxes.Append
                 (Line_Box'(Box       => B,
                            Parent    => Parent,
                            Run_Pos   => Natural (Line_Runs.Length),
                            Has_Start => B.First,
                            Has_End   => False,
                            Primary   => B.Slot,
                            Seq       => Flow.Line_Seq));
               Flow.Line_Seq := Flow.Line_Seq + 1;
               B.Line_Box := Natural (Flow.Line_Boxes.Last_Index);
            end if;
            Parent := B.Line_Box;
         end;
      end loop;
   end Join_Line;

   procedure New_Line (C : in out Layout_Context) is
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Line_Base_H : Pixel_Type renames C.Flow.Line_Base_H;
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
   begin
      Finalize_Line (C);
      Y := Y + Current_Line_H;
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
      X := Line_Start (C);
      Line_Runs.Clear;
      Pending_Space := False;
      Flow.Ends_In_Space := False;
      Flow.Break_Next := False;
   end New_Line;

   function Line_Edge_Aligned (C : Layout_Context; Style : Resolved_Style) return Boolean is
     (Style.Vertical_Align in VA_Top | VA_Bottom);

   procedure Wrap_Line (C : in out Layout_Context) is
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Back_To : Pixel_Type := -1.0;
   begin
      for B of Flow.Open_Boxes loop
         if B.Frag_X >= 0.0 and then not B.Has_Content then
            B.Carry := True;
            if Back_To < 0.0 then
               Back_To := B.Frag_X - B.Lead;
            end if;
         end if;
      end loop;
      if Back_To >= 0.0 then
         X := Back_To;
      end if;

      New_Line (C);

      for B of Flow.Open_Boxes loop
         if B.Carry then
            X := X + B.Lead;
            B.Frag_X := X;
            X := X + B.Edge;
            B.Carry := False;
         end if;
      end loop;
   end Wrap_Line;

   function Border_Edges (C : Layout_Context; Style : Resolved_Style) return Edge_Pixels is
      Font : constant Pixel_Type := Local_Font_Size_Px (C, Style);

      function Side (E : Edge) return Pixel_Type is
         Kind : constant Border_Style_Kind :=
           (case Style.Border_Style.Kind is
               when Gap_Uniform => Style.Border_Style.All_Edges,
               when Per_Edge    => Style.Border_Style.Edges (E));
         Width : constant Length_Value :=
           (case Style.Border_Width.Kind is
               when Gap_Uniform => Style.Border_Width.All_Edges,
               when Per_Edge    => Style.Border_Width.Edges (E));
      begin
         return (if Kind in None_Style | Hidden then 0.0
                 else Pixel_Type'Max (0.0, Local_Length_To_Px (C, Width, 0.0, Font)));
      end Side;
   begin
      return (Top    => Side (Top),
              Right  => Side (Right),
              Bottom => Side (Bottom),
              Left   => Side (Left));
   end Border_Edges;

   function Panel_Style
     (Style : Resolved_Style; Border : Edge_Pixels) return Resolved_Style
   is
      Result : Resolved_Style := Style;
   begin
      Result.Border_Width :=
        (Kind  => Per_Edge,
         Edges => [Top    => Pixels_As_Length (Border.Top),
                   Right  => Pixels_As_Length (Border.Right),
                   Bottom => Pixels_As_Length (Border.Bottom),
                   Left   => Pixels_As_Length (Border.Left)]);
      return Result;
   end Panel_Style;

   procedure Emit_Box_Fragments (C : in out Layout_Context; Shift_X : Pixel_Type) is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Baseline : constant Pixel_Type := Y + Current_Line_Ascent;
   begin
      for F of Flow.Line_Fragments loop
         declare
            B      : Inline_Box renames F.Box;
            Border : Edge_Pixels := B.Border;
            Left   : constant Pixel_Type := F.X1;
            --  Its content area: on the baseline, or against the line's
            --  top or bottom edge.
            Content_Top : constant Pixel_Type :=
              (case B.Align is
                  when VA_Top    => Y,
                  when VA_Bottom => Y + Current_Line_H - (B.Ascent + B.Descent),
                  when others    => Baseline - B.Ascent);
            Top    : constant Pixel_Type :=
              Content_Top - B.Padding.Top - Border.Top;
            Bottom : constant Pixel_Type :=
              Content_Top + B.Ascent + B.Descent + B.Padding.Bottom + Border.Bottom;
            Style  : Resolved_Style;
            It     : Item :=
              Make_Panel
                (Any_Part,
                 (X      => Left + Shift_X,
                  Y      => Top,
                  Width  => Pixel_Type'Max (0.0, F.X2 - Left),
                  Height => Bottom - Top),
                 0);
         begin
            if not F.Has_Left then
               Border.Left := 0.0;
            end if;
            if not F.Has_Right then
               Border.Right := 0.0;
            end if;
            Style := Panel_Style (B.Style, Border);
            --  A box broken across lines is sliced: no rounding where
            --  it breaks.
            if not (F.Has_Left and then F.Has_Right) then
               declare
                  R : Corner_Radii :=
                    (case Style.Border_Radius.Kind is
                        when Gap_Uniform => [others => Style.Border_Radius.All_Corners],
                        when Per_Corner  => Style.Border_Radius.Corners);
               begin
                  if not F.Has_Left then
                     R (Top_Left) := Zero_Length;
                     R (Bottom_Left) := Zero_Length;
                  end if;
                  if not F.Has_Right then
                     R (Top_Right) := Zero_Length;
                     R (Bottom_Right) := Zero_Length;
                  end if;
                  Style.Border_Radius := (Kind => Per_Corner, Corners => R);
               end;
            end if;
            It.Has_Style_Override := True;
            It.Style_Override := Intern_Used (Style);
            if B.Drawn then
               Result.Items.Replace_Element (F.Slot, It);
            end if;
            if Length (B.Href) > 0 or else B.Toggles then
               declare
                  DX, DY : Pixel_Type;
                  G      : Rectangle := It.Geometry;
               begin
                  Closed_Offsets (C, B.Shift, DX, DY);
                  G.X := G.X + DX;
                  G.Y := G.Y + DY;
                  Result.Links.Append
                    (Link_Fragment'(Geometry => G, Href => B.Href, Node => B.Node,
                                    Hidden => Is_Unseen (B.Style)));
               end;
            end if;
         end;
      end loop;
      Flow.Line_Fragments.Clear;
   end Emit_Box_Fragments;

   procedure Fill_Mask (C : Layout_Context; Panel : Positive) is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Style  : constant Resolved_Style := Ref (Result.Items (Panel).Style_Override).all;
      Border : constant Edge_Pixels := Border_Edges (C, Style);
      Outer  : constant Rectangle := Result.Items (Panel).Geometry;
      Box    : constant Rectangle :=
        (X      => Outer.X + Border.Left,
         Y      => Outer.Y + Border.Top,
         Width  => Pixel_Type'Max (0.0, Outer.Width - Border.Left - Border.Right),
         Height => Pixel_Type'Max (0.0, Outer.Height - Border.Top - Border.Bottom));
      URL   : constant String := Text_Of (Style.Mask_Image.URI);
      Img   : constant Adi.Image.Image_Handle := Resolve_Image (Self, URL);
      Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);
      Font  : constant Pixel_Type := Local_Font_Size_Px (C, Style);
      Iw, Ih, W, H : Pixel_Type := 0.0;

      --  Where along an axis Free wide the image starts.
      function Offset (V : Length_Value; Free : Pixel_Type) return Pixel_Type is
        (Local_Length_To_Px (C, V, Container_Size => Free, Font_Size => Font));

      function Keyword_Offset (K : Object_Position_Keyword; Free : Pixel_Type) return Pixel_Type is
        (case K is
            when Pos_Left | Pos_Top     => 0.0,
            when Pos_Right | Pos_Bottom => Free,
            when others                 => Free / 2.0);
   begin
      declare
         P : Item renames Result.Items.Reference (Panel).Element.all;
      begin
         if P.Has_Style_Override then
            declare
               Clear : Resolved_Style := Ref (P.Style_Override).all;
            begin
               Clear.Background_Color := Default_Background;
               Clear.Current_Colored (CC_Background) := False;
               P.Style_Override := Intern_Used (Clear);
            end;
         end if;
      end;

      if not Adi.Image.Is_Valid (Img) or else Box.Width <= 0.0 or else Box.Height <= 0.0 then
         return;
      end if;
      Adi.Image.Get_Size (Img, Iw, Ih);
      Iw := Iw * Scale;
      Ih := Ih * Scale;
      if Iw <= 0.0 or else Ih <= 0.0 then
         return;
      end if;

      case Style.Mask_Size.Kind is
         when Mask_Auto =>
            W := Iw;
            H := Ih;
         when Mask_Contain | Mask_Cover =>
            declare
               R : constant Pixel_Type :=
                 (if Style.Mask_Size.Kind = Mask_Contain
                  then Pixel_Type'Min (Box.Width / Iw, Box.Height / Ih)
                  else Pixel_Type'Max (Box.Width / Iw, Box.Height / Ih));
            begin
               W := Iw * R;
               H := Ih * R;
            end;
         when Mask_Lengths =>
            declare
               M : Mask_Size_Value renames Style.Mask_Size;
            begin
               if not M.Auto_Width then
                  W := Local_Length_To_Px (C, M.Width, Container_Size => Box.Width, Font_Size => Font);
               end if;
               if not M.Auto_Height then
                  H := Local_Length_To_Px (C, M.Height, Container_Size => Box.Height, Font_Size => Font);
               end if;
               if M.Auto_Width and then M.Auto_Height then
                  W := Iw;
                  H := Ih;
               elsif M.Auto_Width then
                  W := H * Iw / Ih;
               elsif M.Auto_Height then
                  H := W * Ih / Iw;
               end if;
            end;
      end case;
      --  NaN too.
      if not (W >= 0.5 and then H >= 0.5) then
         return;
      end if;
      W := Pixel_Type'Min (W, Max_Mask_Extent);
      H := Pixel_Type'Min (H, Max_Mask_Extent);

      declare
         P  : Object_Position_Value renames Style.Mask_Position;
         DX : constant Pixel_Type :=
           (if P.Kind = Keyword_Pos then Keyword_Offset (P.H_Keyword, Box.Width - W)
            else Offset (P.X_Offset, Box.Width - W));
         DY : constant Pixel_Type :=
           (if P.Kind = Keyword_Pos then Keyword_Offset (P.V_Keyword, Box.Height - H)
            else Offset (P.Y_Offset, Box.Height - H));
         PW : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (W)));
         PH : constant Positive := Positive (Pixel_Type'Max (1.0, Pixel_Type'Rounding (H)));
         Sil : constant Adi.Image.Image_Handle := Mask_Silhouette (Self, URL, Img, PW, PH);
      begin
         if Adi.Image.Is_Valid (Sil) then
            declare
               It       : Item := Make_Image (Any_Part, (Box.X + DX, Box.Y + DY, W, H), Sil, 1);
               Override : Resolved_Style := Panel_Style (Style, Zero_Edges);
            begin
               Override.Background_Color := Default_Background;
               Override.Color := Used_Color (Style.Background_Color, Style.Color);
               --  Style is used already, and a new color leaves no field
               --  taken from it.
               Override.Current_Colored := No_Current_Color_Fields;
               Override.Object_Fit := Fit_Fill;
               It.Has_Style_Override := True;
               It.Style_Override := Intern_Used (Override);
               Result.Items.Replace_Element (Panel + 1, It);
            end;
         end if;
      end;
   end Fill_Mask;

   function Clear_Side_Of (C : Layout_Context; Mode : Clear_Kind) return Adi.HTML_Floats.Clear_Side is
     (case Mode is
         when Clear_None  => Adi.HTML_Floats.None,
         when Clear_Left  => Adi.HTML_Floats.Left,
         when Clear_Right => Adi.HTML_Floats.Right,
         when Clear_Both  => Adi.HTML_Floats.Both);

   procedure Clear_Floats (C : in out Layout_Context; Mode : Clear_Kind; Margin_Top : Pixel_Type) is
      Flow : Flow_State renames C.Flow;
      Y : Pixel_Type renames C.Flow.Y;
   begin
      if Mode = Clear_None or else Adi.HTML_Floats.Is_Empty (Flow.Floats) then
         return;
      end if;
      declare
         Natural_Top : constant Pixel_Type :=
           Y + Pending_With (C, Margin_Top);
         Cleared : constant Pixel_Type :=
           Adi.HTML_Floats.Clear_Y (Flow.Floats, Clear_Side_Of (C, Mode), Natural_Top);
      begin
         if Cleared > Natural_Top then
            Flush_Pending_Margin (C);
            Y := Cleared - Pixel_Type'Max (0.0, Margin_Top);
         end if;
      end;
   end Clear_Floats;

   procedure Flush_Pending_Margin (C : in out Layout_Context) is
      Result : Document_Layout renames C.Result.all;
      Y : Pixel_Type renames C.Flow.Y;
      Pending_Tops : Pending_Top_Vectors.Vector renames C.Flow.Pending_Tops;
   begin
      if Pending_Margin (C) /= 0.0 then
         Y := Y + Pending_Margin (C);
         Set_Pending (C, 0.0);
      end if;
      for Idx of Pending_Tops loop
         Result.Items.Reference (Idx).Geometry.Y := Y;
      end loop;
      Pending_Tops.Clear;
   end Flush_Pending_Margin;

   function Stored_Level
     (C    : Layout_Context;
      Node : Natural; Byte : Positive; Para : out Bidi_Level) return Integer
   is
      Flow : Flow_State renames C.Flow;
      Bidi_Nodes : Bidi_Node_Vectors.Vector renames C.Bidi_Nodes;
      Bidi_Store : Level_Byte_Vectors.Vector renames C.Bidi_Store;
   begin
      Para := Flow.Bidi_Para;
      if Node = 0 or else Node > Natural (Bidi_Nodes.Length)
        or else Bidi_Nodes (Node).First = 0
        or else Bidi_Nodes (Node).First + Byte - 1 > Natural (Bidi_Store.Length)
      then
         return -1;
      end if;
      declare
         V : constant Level_Byte := Bidi_Store (Bidi_Nodes (Node).First + Byte - 1);
      begin
         Para := (if V >= Bidi_RTL_Para then 1 else 0);
         return Integer (V mod Bidi_RTL_Para);
      end;
   end Stored_Level;

   function Line_Of (C : in out Layout_Context; Style : Resolved_Style) return Line_Metrics is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Last_Line_Key : Line_Key renames C.Last_Line_Key;
      Last_Line : Line_Metrics renames C.Last_Line;
      Last_Line_Valid : Boolean renames C.Last_Line_Valid;
      Key : constant Line_Key := Line_Key_Of (Style);
   begin
      if not Last_Line_Valid or else Key /= Last_Line_Key then
         Last_Line :=
           Measure_Line (Style, Self.Content_Scale, Root_Font_Px, Content.Width, Content.Height);
         Last_Line_Key := Key;
         Last_Line_Valid := True;
      end if;
      return Last_Line;
   end Line_Of;

   procedure Add_Outside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style)
   is
      Placing_Marker : Boolean renames C.Placing_Marker;
      X : Pixel_Type renames C.Flow.X;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Saved_X  : constant Pixel_Type := X;
      --  Before the content edge Saved_X: at its right in rtl.
      Marker_X : constant Pixel_Type :=
        (if Style.Direction = Dir_RTL then Saved_X + Marker_Gap
         else Saved_X - Marker_Gap - Marker_Width);
      Runs     : constant Natural := Natural (Line_Runs.Length);
   begin
      Placing_Marker := True;
      case Marker.Kind is
         when No_Marker =>
            null;
         when Text_Marker =>
            X := Marker_X;
            Add_Text_Run (C, To_String (Marker.Text), "", Style);
            X := Saved_X;
         when Image_Marker =>
            X := Marker_X;
            Add_Image_Run (C, Marker.Img, Marker_Width, Marker_Height, "",
                           Style);
            X := Saved_X;
      end case;
      Placing_Marker := False;
      for R in Runs + 1 .. Natural (Line_Runs.Length) loop
         Line_Runs.Reference (R).Marker := True;
      end loop;
   end Add_Outside_Marker_Run;

   procedure Place_Pending_Markers (C : in out Layout_Context) is
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Waiting : constant Pending_Marker_Vectors.Vector := Flow.Pending_Markers;
      Saved_X : constant Pixel_Type := X;
   begin
      Flow.Pending_Markers.Clear;
      for M of Waiting loop
         X := M.Left;
         Add_Outside_Marker_Run (C, M.Marker, M.Width, M.Height, M.Gap, M.Style);
      end loop;
      X := Saved_X;
   end Place_Pending_Markers;

   procedure Add_Inside_Marker_Run
     (C            : in out Layout_Context;
      Marker       : List_Marker_Run;
      Marker_Width : Pixel_Type;
      Marker_Height : Pixel_Type;
      Marker_Gap   : Pixel_Type;
      Style        : Resolved_Style)
   is
      Placing_Inside_Marker : Boolean renames C.Placing_Inside_Marker;
      X : Pixel_Type renames C.Flow.X;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Runs : constant Natural := Natural (Line_Runs.Length);
   begin
      case Marker.Kind is
         when No_Marker =>
            null;
         when Text_Marker =>
            Placing_Inside_Marker := True;
            Add_Text_Run (C, To_String (Marker.Text), "", Style);
            Placing_Inside_Marker := False;
            X := X + Marker_Gap;
         when Image_Marker =>
            Placing_Inside_Marker := True;
            Add_Image_Run (C, Marker.Img, Marker_Width, Marker_Height, "",
                           Style);
            Placing_Inside_Marker := False;
            X := X + Marker_Gap;
      end case;
      --  A reordered line places the marker with its gap.
      if Marker.Kind /= No_Marker and then Natural (Line_Runs.Length) > Runs then
         Line_Runs.Reference (Line_Runs.Last_Index).Gap := Marker_Gap;
      end if;
   end Add_Inside_Marker_Run;

   procedure Shift_Line (C : in out Layout_Context; Delta_Y : Pixel_Type) is
      Result : Document_Layout renames C.Result.all;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
   begin
      if Delta_Y <= 0.0 then
         return;
      end if;

      for Run of Line_Runs loop
         declare
            Item_Ref : Item renames Result.Items.Reference (Run.Item_Index).Element.all;
         begin
            if Item_Ref.Kind = Text_Item then
               Item_Ref.Text_Offset_Y := Item_Ref.Text_Offset_Y + Delta_Y;
            else
               Item_Ref.Geometry.Y := Item_Ref.Geometry.Y + Delta_Y;
            end if;
         end;
         Move_Atomic (C, Run, 0.0, Delta_Y);

         if Run.Link_Index > 0 and then Run.Link_Index <= Natural (Result.Links.Length) then
            declare
               Link_Ref : Link_Fragment renames
                 Result.Links.Reference (Positive (Run.Link_Index)).Element.all;
            begin
               Link_Ref.Geometry.Y := Link_Ref.Geometry.Y + Delta_Y;
            end;
         end if;
      end loop;
   end Shift_Line;

   procedure Reserve_Box_Slots (C : in out Layout_Context; Level : Integer := -1) is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
   begin
      for B of Flow.Open_Boxes loop
         if B.Drawn and then B.Slot = 0 then
            Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
            B.Slot := Natural (Result.Items.Last_Index);
            B.Slot_Level := Level;
            Note_Box_Item (C, B, B.Slot);
         elsif B.Drawn and then Level >= 0 and then B.Line_Box /= 0
           and then B.Slot_Level /= Level
           and then Natural (Flow.Line_Slots.Length) < Max_Bidi_Line_Slots
         then
            Result.Items.Append (Make_Panel (Any_Part, (0.0, 0.0, 0.0, 0.0), 0));
            Flow.Line_Slots.Append
              (Line_Slot'(Owner => B.Line_Box, Slot => Natural (Result.Items.Last_Index)));
            B.Slot_Level := Level;
            Note_Box_Item (C, B, Natural (Result.Items.Last_Index));
         end if;
      end loop;
   end Reserve_Box_Slots;

   procedure Note_Run (C : in out Layout_Context; Run_X : Pixel_Type; Level : Integer := -1) is
      Flow : Flow_State renames C.Flow;
   begin
      for B of Flow.Open_Boxes loop
         if B.Frag_X < 0.0 then
            B.Frag_X := Run_X;
         end if;
         B.Has_Content := True;
      end loop;
      if Flow.Bidi_Block then
         Join_Line (C, Natural (Flow.Open_Boxes.Length));
         for B of Flow.Open_Boxes loop
            if B.Slot_Level < 0 then
               B.Slot_Level := Level;
            end if;
         end loop;
      end if;
   end Note_Run;

   function Innermost_Box (C : Layout_Context) return Natural is
     (if C.Flow.Open_Boxes.Is_Empty then 0 else C.Flow.Open_Boxes.Last_Element.Line_Box);

   function Baseline_Shift
     (C     : Layout_Context;
      Style : Resolved_Style; Ascent, Descent : Pixel_Type) return Pixel_Type
   is
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Font : constant Pixel_Type := Local_Font_Size_Px (C, Style);
   begin
      case Style.Vertical_Align is
         when VA_Baseline | VA_Top | VA_Bottom => return 0.0;
         when VA_Sub      => return 0.3 * Font;
         when VA_Super    => return -0.5 * Font;
         when VA_Text_Top => return Ascent - Line_Base_Ascent;
         when VA_Text_Bottom => return Line_Base_Descent - Descent;
         --  The middle of the run on the parent's baseline raised by
         --  half its x-height, taken as half its ascent.
         when VA_Middle   => return (Ascent - Descent) / 2.0 - Line_Base_Ascent / 4.0;
      end case;
   end Baseline_Shift;

   function Wrap_Allowed (Style : Resolved_Style) return Boolean is
   begin
      return Style.Text_Wrap_Mode = TWM_Wrap
        and then Style.White_Space /= WS_Nowrap
        and then Style.White_Space /= WS_Pre;
   end Wrap_Allowed;

   function Add_Link_Fragment
     (C      : Layout_Context;
      Geom   : Rectangle;
      Href   : String;
      Hidden : Boolean) return Natural is
      Result : Document_Layout renames C.Result.all;
      Link_Node : Natural renames C.Link_Node;
   begin
      if Href'Length = 0 then
         return 0;
      end if;

      Result.Links.Append
        (New_Item => Link_Fragment'(Geometry => Geom,
                                    Href     => To_Unbounded_String (Href),
                                    Node     => Link_Node,
                                    Hidden   => Hidden));
      return Natural (Result.Links.Last_Index);
   end Add_Link_Fragment;

   function Lead_Offset (C : Layout_Context; Text : String; Style : Resolved_Style) return Pixel_Type is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Current_Line_RTL : Boolean renames C.Flow.Current_Line_RTL;
      Last : Natural := Text'First - 1;
   begin
      while Last < Text'Last and then Text (Last + 1) = ' ' loop
         Last := Last + 1;
      end loop;
      if Last < Text'First or else Last = Text'Last
        or else Adi.Bidi.Is_Shaped_RTL (Text, Style.Direction, Style.Unicode_Bidi)
                = Current_Line_RTL
      then
         return 0.0;
      end if;
      declare
         W : constant Pixel_Type :=
           Measure_Text
             (C.View.all.Doc.all, Style, Text (Text'First .. Last), Self.Content_Scale, Root_Font_Px,
              Content.Width, Content.Height).Width;
      begin
         return (if Current_Line_RTL then -W else W);
      end;
   end Lead_Offset;

   function Record_Run
     (C      : in out Layout_Context;
      First  : Positive;
      Length : Natural;
      Style  : Resolved_Style) return Natural
   is
      Runs  : Text_Run_Vectors.Vector renames C.Result.Runs;
      Space : Text_Position renames C.Flow.Space_At;
      Node  : constant Natural := (if Length = 0 then Space.Node else C.Bidi_Source);
   begin
      if C.Placing_Marker or else C.Placing_Inside_Marker or else C.Open_Trial /= null then
         return 0;
      elsif not Is_Recorded (C, Node, Style) then
         --  The space before what is not the document's own is.
         if Space.Node > 0 then
            Runs.Append (Text_Run'(Start => Space, Length => 0, Kind => Collapsed_Space));
            Space := (others => <>);
         end if;
         return 0;
      end if;
      Runs.Append
        (Text_Run'
           (Start  => (if Length = 0 then Space else (Node, First)),
            Length => Length,
            Kind   =>
              (if Length = 0 then Collapsed_Space
               elsif Space.Node = 0 then Words
               else Spaced_Words)));
      Space := (others => <>);
      return Runs.Last_Index;
   end Record_Run;

   procedure Record_Undrawn
     (C : in out Layout_Context; First : Positive; Length : Natural; Style : Resolved_Style)
   is
      Run : constant Natural := Record_Run (C, First, Length, Style);
      pragma Unreferenced (Run);
   begin
      null;
   end Record_Undrawn;

   procedure Add_Text_Run
     (C           : in out Layout_Context;
      Text        : String;
      Href        : String;
      Style       : Resolved_Style;
      Space_Break : Boolean := False;
      Source      : Natural := 0;
      Lead        : Natural := 0)
   is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Flow : Flow_State renames C.Flow;
      Last_Run_Style : Resolved_Style renames C.Last_Run_Style;
      Last_Run_Handle : Resolved_Handle renames C.Last_Run_Handle;
      Last_Run_Valid : Boolean renames C.Last_Run_Valid;
      Placing_Marker : Boolean renames C.Placing_Marker;
      Placing_Inside_Marker : Boolean renames C.Placing_Inside_Marker;
      Bidi_Source : Natural renames C.Bidi_Source;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Slice_First : Integer := Text'First;
      Slice_Last  : constant Integer := Text'Last;
      Draw_Text   : Unbounded_String := Null_Unbounded_String;
      Run_W       : Pixel_Type := 0.0;
      Run_H       : Pixel_Type := 1.0;
      Run_Ascent  : Pixel_Type := 1.0;
      Run_Descent : Pixel_Type := 0.0;
   begin
      if Text'Length = 0 then
         return;
      end if;

      Flow.Break_Next := False;
      Flush_Pending_Margin (C);

      --  Before a marker goes on the line, which it would then hold;
      --  a leading space is not drawn at the start of a line.
      if Room_Wanted (C) then
         declare
            First : Integer := Text'First;
         begin
            while First <= Text'Last and then Text (First) = ' ' loop
               First := First + 1;
            end loop;
            if First <= Text'Last then
               declare
                  Size : constant Size_2D :=
                    Measure_Text
                      (C.View.all.Doc.all, Style, Text (First .. Text'Last), Self.Content_Scale, Root_Font_Px,
                       Content.Width, Content.Height);
               begin
                  Make_Room (C, Size.Width, Size.Height);
               end;
            end if;
         end;
      end if;

      if not Flow.Pending_Markers.Is_Empty then
         Place_Pending_Markers (C);
      end if;

      if (Wrap_Allowed (Style) or else Space_Break)
        and then not Placing_Marker
        and then Has_Line_Content (C)
        and then not (not Space_Break and then After_Atomic (C)
                      and then Adi.Line_Breaks.Glues_Atomic (Text, Before => False))
         and then X
           + Measure_Text
               (C.View.all.Doc.all, Style,
                Text,
                Self.Content_Scale,
                Root_Font_Px,
                Content.Width,
                Content.Height).Width > Line_End (C) + Fit_Slack
      then
         Wrap_Line (C);
         while Slice_First <= Slice_Last and then Text (Slice_First) = ' ' loop
            Slice_First := Slice_First + 1;
         end loop;
         --  The node's own spaces among them are not drawn, but copied.
         if Source > 0 and then Slice_First > Text'First + Lead then
            Record_Undrawn (C, Source, Slice_First - Text'First - Lead, Style);
         end if;
      end if;

      if Slice_First > Slice_Last then
         return;
      end if;

      declare
         S : String renames Text (Slice_First .. Slice_Last);
      begin
         Draw_Text := To_Unbounded_String (S);
      end;

      Run_W :=
        Measure_Text
          (C.View.all.Doc.all, Style,
           To_String (Draw_Text),
           Self.Content_Scale,
           Root_Font_Px,
           Content.Width,
           Content.Height).Width;
      declare
         Line : constant Line_Metrics := Line_Of (C, Style);
      begin
         Run_H := Line.Height;
         Run_Ascent := Line.Ascent;
         Run_Descent := Line.Descent;
      end;

      if Line_Edge_Aligned (C, Style) then
         Current_Line_H :=
           Pixel_Type'Max (Current_Line_H, Run_Ascent + Run_Descent);
      else
         declare
            Shift : constant Pixel_Type := Baseline_Shift (C, Style, Run_Ascent, Run_Descent);
         begin
            Run_Ascent := Run_Ascent - Shift;
            Run_Descent := Run_Descent + Shift;
         end;

         if Run_Ascent > Current_Line_Ascent then
            declare
               Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
            begin
               Current_Line_Ascent := Run_Ascent;
               Shift_Line (C, Shift_Amount);
            end;
         end if;

         if Run_Descent > Current_Line_Descent then
            Current_Line_Descent := Run_Descent;
         end if;

         Current_Line_H :=
           Pixel_Type'Max
             (Current_Line_H,
              Pixel_Type'Max (Run_H, Current_Line_Ascent + Current_Line_Descent));
      end if;

      declare
         function Piece_Shaping (Level : Natural) return Adi.Bidi.Shaping is
           (if Level mod 2 = 1 then Adi.Bidi.Shape_RTL else Adi.Bidi.Shape_LTR);

         --  One item of Text (First .. Last) at X0, W wide; Level, 0 or
         --  more, on a reordered line, shaped in its direction when Shape.
         procedure Emit_Piece
           (First, Last : Positive; X0, W : Pixel_Type; Level : Integer; Shape : Boolean)
         is
            Piece : String renames Text (First .. Last);
            --  Past the spaces before it, which are not the node's.
            Own   : constant Positive := Positive'Max (First, Text'First + Lead);
            Geom : constant Rectangle :=
              (X => X0, Y => Y, Width => W, Height => Current_Line_H);
            It : Item :=
              Make_Text
                 ((if Href'Length > 0 then Indicator_Part else Text_Part),
                  Geom,
                  Piece,
                  1);
            Item_Index : Positive;
            Link_Index : Natural := 0;
            Render_Style : Resolved_Style := Style;
         begin
            It.Wrap_Text := False;
            It.Text_Offset_Y := Current_Line_Ascent - Run_Ascent;
            It.Text_Offset_X := (if Level >= 0 then 0.0 else Lead_Offset (C, Piece, Style));
            It.Has_Style_Override := True;
            Render_Style.Font_Size := Pixels_As_Length (Local_Font_Size_Px (C, Style));
            if Level >= 0 and then Shape then
               It.Shaping := Piece_Shaping (Level);
            end if;
            if not Last_Run_Valid or else Render_Style /= Last_Run_Style then
               Last_Run_Style := Render_Style;
               Last_Run_Handle := Intern_Used (Render_Style);
               Last_Run_Valid := True;
            end if;
            It.Style_Override := Last_Run_Handle;
            It.Source :=
              (if Source = 0 then Record_Run (C, 1, 0, Style)
               else Record_Run (C, Source + (Own - Text'First - Lead), Last - Own + 1, Style));
            Reserve_Box_Slots (C, Level);
            Result.Items.Append (It);

            Item_Index := Positive (Result.Items.Last_Index);
            Link_Index := Add_Link_Fragment (C, Geom, Href, Is_Unseen (Style));
            Note_Run (C, Geom.X, Level);
            Flow.Ends_In_Space := False;
            Line_Runs.Append
              (New_Item =>
                 Line_Run_Record'
                   (Item_Index => Item_Index,
                    Link_Index => Link_Index,
                    Align      => Style.Vertical_Align,
                    Height     => Run_Ascent + Run_Descent,
                    Marker     => False,
                    Level      => Bidi_Level (Integer'Max (0, Level)),
                    Box        => Innermost_Box (C),
                    Gap        => 0.0,
                    others     => <>));
         end Emit_Piece;
      begin
         if not Flow.Bidi_Block or else Placing_Marker then
            Emit_Piece (Slice_First, Slice_Last, X, Run_W, -1, False);
            X := X + Run_W;
            return;
         elsif Placing_Inside_Marker then
            Emit_Piece (Slice_First, Slice_Last, X, Run_W, Integer (Flow.Bidi_Para), False);
            X := X + Run_W;
            return;
         end if;

         --  On a reordered line: one item per run of a level.
         declare
            Body_First : constant Integer := Text'First + Lead;
            Para       : Bidi_Level;
            Sourced    : constant Boolean :=
              Source > 0 and then Stored_Level (C, Bidi_Source, Source, Para) >= 0;
            Spaces     : constant Boolean :=
              (for all I in Slice_First .. Slice_Last => Text (I) = ' ');
            --  Text's levels as a paragraph of its own, when they are
            --  not the node's.
            Own        : Level_Byte_Vectors.Vector;

            function Level_At (I : Integer) return Natural is
               P : Bidi_Level;
            begin
               if I < Body_First then
                  return Flow.Space_Level;
               elsif Sourced then
                  return Natural'Max
                    (0, Stored_Level (C, Bidi_Source, Source + (I - Body_First), P));
               elsif Spaces then
                  return Flow.Space_Level;
               else
                  return Natural (Own (I - Text'First + 1) mod Bidi_RTL_Para);
               end if;
            end Level_At;

            A      : Integer := Slice_First;
            Pieces : Natural := 0;
         begin
            if Sourced then
               --  The paragraph of its last character, after any
               --  separator in it.
               if Stored_Level (C, Bidi_Source, Source + (Slice_Last - Body_First), Para) >= 0 then
                  Flow.Bidi_Para := Para;
               end if;
            elsif not Spaces then
               Resolve_Own_Levels (Text, Flow.Bidi_Para, Own);
            end if;
            while A <= Slice_Last loop
               declare
                  Lv : constant Natural := Level_At (A);
                  B  : Integer := A;
               begin
                  Pieces := Pieces + 1;
                  if Pieces = Max_Bidi_Run_Pieces then
                     B := Slice_Last;
                  end if;
                  while B < Slice_Last and then Level_At (B + 1) = Lv loop
                     B := B + 1;
                  end loop;
                  declare
                     Piece : String renames Text (A .. B);
                     --  Measured as it is shaped, when that is not
                     --  the shaper's guess.
                     Guess : constant Boolean :=
                       Adi.Bidi."=" (Adi.Bidi.First_Strong (Piece), Adi.Bidi.Strong_RTL)
                       = (Lv mod 2 = 1);
                     W     : constant Pixel_Type :=
                       (if A = Slice_First and then B = Slice_Last and then Guess then Run_W
                        else Measure_Text
                               (C.View.all.Doc.all, Style, Piece, Self.Content_Scale, Root_Font_Px,
                                Content.Width, Content.Height,
                                (if Guess then Adi.Bidi.Shape_Default
                                 else Piece_Shaping (Lv))).Width);
                  begin
                     Emit_Piece (A, B, X, W, Lv, True);
                     X := X + W;
                  end;
                  A := B + 1;
               end;
            end loop;
         end;
      end;
   end Add_Text_Run;

   --  An image item at Geom, its box drawn in Style.
   function Image_Item
     (C     : Layout_Context;
      Img   : Adi.Image.Image_Handle;
      Geom  : Rectangle;
      Style : Resolved_Style) return Item
   is
      It       : Item := Make_Image (Icon_Part, Geom, Img, 1);
      Override : Resolved_Style := Panel_Style (Style, Border_Edges (C, Style));
   begin
      if Img /= Adi.Image.Null_Image_Handle
        and then Adi.Image.Is_Tintable (Img)
      then
         Override.Object_Fit := Fit_Scale_Down;
         Override.Object_Position := Object_Position (Pos_Center, Pos_Top);
      end if;
      It.Has_Style_Override := True;
      It.Style_Override := Intern_Used (Override);
      return It;
   end Image_Item;

   procedure Add_Image_Run
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Href       : String;
      Style      : Resolved_Style;
      Node       : Natural := 0)
   is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      Placing_Marker : Boolean renames C.Placing_Marker;
      Placing_Inside_Marker : Boolean renames C.Placing_Inside_Marker;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      Run_Ascent  : Pixel_Type := Height;
      Run_Descent : Pixel_Type := 0.0;
      Top_Y       : Pixel_Type := 0.0;
      Full_Geom   : Rectangle := (0.0, 0.0, 0.0, 0.0);
   begin
      if Width <= 0.0 or else Height <= 0.0 then
         return;
      end if;

      Flow.Break_Next := False;
      Flush_Pending_Margin (C);
      Make_Room (C, Width, Height);
      if not Flow.Pending_Markers.Is_Empty then
         Place_Pending_Markers (C);
      end if;

      if Wrap_Allowed (Style)
        and then not Placing_Marker
        and then Has_Line_Content (C)
        and then X + Width > Line_End (C) + Fit_Slack
      then
         Wrap_Line (C);
      end if;

      if Line_Edge_Aligned (C, Style) then
         Current_Line_H := Pixel_Type'Max (Current_Line_H, Height);
      else
         declare
            Shift : constant Pixel_Type := Baseline_Shift (C, Style, Run_Ascent, Run_Descent);
         begin
            Run_Ascent := Run_Ascent - Shift;
            Run_Descent := Run_Descent + Shift;
         end;

         if Run_Ascent > Current_Line_Ascent then
            declare
               Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
            begin
               Current_Line_Ascent := Run_Ascent;
               Shift_Line (C, Shift_Amount);
            end;
         end if;

         if Run_Descent > Current_Line_Descent then
            Current_Line_Descent := Run_Descent;
         end if;

         Current_Line_H :=
           Pixel_Type'Max
             (Current_Line_H,
              Pixel_Type'Max (Height, Current_Line_Ascent + Current_Line_Descent));
      end if;

      Top_Y := Y + (Current_Line_Ascent - Run_Ascent);
      Full_Geom :=
        (X      => X,
         Y      => Top_Y,
         Width  => Width,
         Height => Height);

      declare
         Item_Index : Positive;
         Link_Index : Natural := 0;
         Para       : Bidi_Level;
         Stored     : constant Integer := Stored_Level (C, Node, 1, Para);
         Level      : constant Integer :=
           (if not Flow.Bidi_Block then -1
            elsif Stored >= 0 and then not Placing_Inside_Marker then Stored
            else Integer (Flow.Bidi_Para));
      begin
         Reserve_Box_Slots (C, Level);
         Result.Items.Append (Image_Item (C, Img, Full_Geom, Style));

         Item_Index := Positive (Result.Items.Last_Index);
         Link_Index := Add_Link_Fragment (C, Full_Geom, Href, Is_Unseen (Style));
         Note_Run (C, Full_Geom.X, Level);
         Flow.Ends_In_Space := False;
         if Level >= 0 then
            Flow.Space_Level := Bidi_Level (Level);
         end if;
         Line_Runs.Append
           (New_Item =>
              Line_Run_Record'
                (Item_Index => Item_Index,
                 Link_Index => Link_Index,
                 Align      => Style.Vertical_Align,
                 Height     => Height,
                 Marker     => False,
                 Level      => Bidi_Level (Integer'Max (0, Level)),
                 Box        => Innermost_Box (C),
                 Gap        => 0.0,
                 others     => <>));
      end;

      X := X + Width;
   end Add_Image_Run;

   procedure Open_Atomic_Run
     (C           : in out Layout_Context;
      A           : in out Atomic_Inline;
      Node        : Positive;
      Outer_W     : Pixel_Type;
      Outer_H     : Pixel_Type;
      Wraps       : Boolean;
      Outer_Link  : String;
      Outer_Style : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Space  : constant Boolean := Pending_Space and then Has_Line_Content (C);
      --  The text before it ends in a character that glues to it.
      Glued  : constant Boolean :=
        not Space and then not C.Flow.Line_Runs.Is_Empty
        and then Result.Items (C.Flow.Line_Runs.Last_Element.Item_Index).Kind = Text_Item
        and then Adi.Line_Breaks.Glues_Atomic
                   (To_String (Result.Items (C.Flow.Line_Runs.Last_Element.Item_Index).Text_Content),
                    Before => True);
      Breaks : constant Boolean :=
        Flow.Break_Next or else (Space and then Flow.Space_Breaks)
        or else (Wraps and then not Glued);
      Space_W : Pixel_Type := 0.0;
   begin
      Pending_Space := False;
      Flow.Break_Next := False;
      Flush_Pending_Margin (C);
      Make_Room (C, Outer_W, Outer_H);
      if not Flow.Pending_Markers.Is_Empty then
         Place_Pending_Markers (C);
      end if;
      if Space then
         Space_W :=
           Measure_Text
             (C.View.all.Doc.all, Outer_Style, " ", Self.Content_Scale, C.Root_Font_Px, C.Content.Width,
              C.Content.Height).Width;
      end if;
      --  A space before it, outside it, unless the line breaks there.
      if Breaks and then Has_Line_Content (C)
        and then X + Space_W + Outer_W > Line_End (C) + Fit_Slack
      then
         Wrap_Line (C);
      elsif Space then
         Add_Text_Run (C, " ", Outer_Link, Outer_Style);
         Flow.Ends_In_Space := True;
      end if;
      --  One lost where the line broke is recorded before its content.
      Record_Undrawn (C, 1, 0, Outer_Style);

      declare
         Para   : Bidi_Level;
         Stored : constant Integer := Stored_Level (C, Node, 1, Para);
      begin
         A.Level :=
           (if not Flow.Bidi_Block then -1
            elsif Stored >= 0 then Stored
            else Integer (Para));
      end;
      Reserve_Box_Slots (C, A.Level);
      declare
         It : Item := Make_Panel (Any_Part, (X, Line_Top (C), 0.0, 0.0), 0);
      begin
         It.Has_Style_Override := True;
         It.Style_Override := Default_Handle;
         Result.Items.Append (It);
      end;
      A.Slot := Natural (Result.Items.Last_Index);
   end Open_Atomic_Run;

   procedure Move_Atomic (C : in out Layout_Context; Run : Line_Run_Record; DX, DY : Pixel_Type) is
      Result : Document_Layout renames C.Result.all;
   begin
      if not Run.Atomic or else (DX = 0.0 and then DY = 0.0) then
         return;
      end if;
      for K in Run.Item_Index + 1 .. Run.Last_Item loop
         declare
            G : Rectangle renames Result.Items.Reference (K).Element.Geometry;
         begin
            G.X := G.X + DX;
            G.Y := G.Y + DY;
         end;
      end loop;
      for K in Run.First_Link .. Run.Last_Link loop
         declare
            G : Rectangle renames Result.Links.Reference (K).Element.Geometry;
         begin
            G.X := G.X + DX;
            G.Y := G.Y + DY;
         end;
      end loop;
      for K in Run.First_Absolute .. Run.Last_Absolute loop
         declare
            E : Absolute_Entry renames C.Absolutes.Reference (K).Element.all;
         begin
            E.Static_X := E.Static_X + DX;
            E.Static_Right := E.Static_Right + DX;
            E.Static_Y := E.Static_Y + DY;
         end;
      end loop;
   end Move_Atomic;

   procedure Close_Atomic_Run
     (C              : in out Layout_Context;
      A              : Atomic_Inline;
      Outer_W        : Pixel_Type;
      Outer_H        : Pixel_Type;
      From_X, From_Y : Pixel_Type;
      Ascent         : Pixel_Type;
      Style          : Resolved_Style;
      Wraps          : Boolean)
   is
      Result : Document_Layout renames C.Result.all;
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Run_Ascent  : Pixel_Type := Ascent;
      Run_Descent : Pixel_Type := Outer_H - Ascent;
      Top_Y       : Pixel_Type;
      Run         : Line_Run_Record;
   begin
      if Line_Edge_Aligned (C, Style) then
         Current_Line_H := Pixel_Type'Max (Current_Line_H, Outer_H);
      else
         declare
            Shift : constant Pixel_Type := Baseline_Shift (C, Style, Run_Ascent, Run_Descent);
         begin
            Run_Ascent := Run_Ascent - Shift;
            Run_Descent := Run_Descent + Shift;
         end;
         if Run_Ascent > Current_Line_Ascent then
            declare
               Shift_Amount : constant Pixel_Type := Run_Ascent - Current_Line_Ascent;
            begin
               Current_Line_Ascent := Run_Ascent;
               Shift_Line (C, Shift_Amount);
            end;
         end if;
         if Run_Descent > Current_Line_Descent then
            Current_Line_Descent := Run_Descent;
         end if;
         Current_Line_H :=
           Pixel_Type'Max
             (Current_Line_H,
              Pixel_Type'Max (Outer_H, Current_Line_Ascent + Current_Line_Descent));
      end if;

      Top_Y := Y + (Current_Line_Ascent - Run_Ascent);
      Result.Items.Reference (A.Slot).Geometry :=
        (X      => X,
         Y      => Top_Y,
         Width  => Pixel_Type'Max (0.0, Outer_W),
         Height => Pixel_Type'Max (0.0, Outer_H));
      Run :=
        (Item_Index     => A.Slot,
         Align          => Style.Vertical_Align,
         Height         => Outer_H,
         Level          => Bidi_Level (Integer'Max (0, A.Level)),
         Box            => Innermost_Box (C),
         Atomic         => True,
         Last_Item      =>
           (if Natural (Result.Items.Last_Index) > A.Slot
            then Natural (Result.Items.Last_Index) else 0),
         First_Link     => A.Links + 1,
         Last_Link      => Natural (Result.Links.Length),
         First_Absolute => A.Absolutes + 1,
         Last_Absolute  => Natural (C.Absolutes.Length),
         others         => <>);
      Move_Atomic (C, Run, X - From_X, Top_Y - From_Y);
      Note_Run (C, X, A.Level);
      Flow.Ends_In_Space := False;
      if A.Level >= 0 then
         Flow.Space_Level := Bidi_Level (A.Level);
      end if;
      C.Flow.Line_Runs.Append (Run);
      X := X + Outer_W;
      Flow.Break_Next := Wraps;
   end Close_Atomic_Run;

   --  Whether a replaced element's box paints anything of its own:
   --  a background, a border or a shadow.
   function Box_Paints (C : Layout_Context; Style : Resolved_Style) return Boolean is
     (Style.Background_Color /= Default_Background
      or else Style.Background_Image /= Default_Background_Image
      or else Style.Box_Shadow /= No_Shadow
      or else Border_Edges (C, Style) /= Zero_Edges);

   --  The picture of a replaced box, in its content box Geom inside
   --  Insets of its border box Border: its corners those of the border
   --  box less the insets, so it is clipped to the content edge's curve
   --  (CSS Backgrounds 3 5.3).
   function Picture_Item
     (C      : Layout_Context;
      Img    : Adi.Image.Image_Handle;
      Geom   : Rectangle;
      Border : Rectangle;
      Insets : Edge_Pixels;
      Style  : Resolved_Style) return Item
   with No_Inline;

   function Picture_Item
     (C      : Layout_Context;
      Img    : Adi.Image.Image_Handle;
      Geom   : Rectangle;
      Border : Rectangle;
      Insets : Edge_Pixels;
      Style  : Resolved_Style) return Item
   is
   begin
      if Insets = Zero_Edges then
         return Image_Item (C, Img, Geom, Style);
      end if;
      declare
         Inner : Resolved_Style := Style;
         R     : constant Corner_Pixels :=
           Resolve_Border_Radius_Px (Style.Border_Radius, Border.Width, Border.Height);
         function Less (V : Float; A, B : Pixel_Type) return Length_Value is
           (Pixels_As_Length (Pixel_Type'Max (0.0, Pixel_Type (V) - Pixel_Type'Max (A, B))));
      begin
         Inner.Border_Radius :=
           Radius (Less (R.Top_Left, Insets.Left, Insets.Top),
                   Less (R.Top_Right, Insets.Right, Insets.Top),
                   Less (R.Bottom_Right, Insets.Right, Insets.Bottom),
                   Less (R.Bottom_Left, Insets.Left, Insets.Bottom));
         Inner.Border_Width := Default_Border_Width;
         return Image_Item (C, Img, Geom, Inner);
      end;
   end Picture_Item;

   --  A replaced box's items at its border box Border: a panel when it
   --  paints, then its picture in its content box, Insets in, when it
   --  has an image or Keep_Empty; and its link over the border box.
   procedure Replaced_Items
     (C      : in out Layout_Context;
      Img    : Adi.Image.Image_Handle;
      Border : Rectangle;
      Insets : Edge_Pixels;
      Href   : String;
      Style  : Resolved_Style;
      Keep_Empty : Boolean)
   with No_Inline;

   procedure Replaced_Items
     (C      : in out Layout_Context;
      Img    : Adi.Image.Image_Handle;
      Border : Rectangle;
      Insets : Edge_Pixels;
      Href   : String;
      Style  : Resolved_Style;
      Keep_Empty : Boolean)
   is
      Result  : Document_Layout renames C.Result.all;
      Content : constant Rectangle :=
        (X      => Border.X + Insets.Left,
         Y      => Border.Y + Insets.Top,
         Width  => Pixel_Type'Max (0.0, Border.Width - Across (Insets)),
         Height => Pixel_Type'Max (0.0, Border.Height - Down (Insets)));
      Link    : Natural;
      pragma Unreferenced (Link);
   begin
      if Box_Paints (C, Style) then
         declare
            It : Item := Make_Panel (Any_Part, Border, 0);
         begin
            It.Has_Style_Override := True;
            It.Style_Override := Intern_Used (Panel_Style (Style, Border_Edges (C, Style)));
            Result.Items.Append (It);
         end;
      end if;
      if (Keep_Empty or else Img /= Adi.Image.Null_Image_Handle)
        and then Content.Width > 0.0 and then Content.Height > 0.0
      then
         Result.Items.Append (Picture_Item (C, Img, Content, Border, Insets, Style));
      end if;
      if Border.Width > 0.0 and then Border.Height > 0.0 then
         Link := Add_Link_Fragment (C, Border, Href, Is_Unseen (Style));
      end if;
   end Replaced_Items;

   procedure Add_Replaced_Run
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Insets     : Edge_Pixels;
      Margins    : Edge_Pixels;
      Href       : String;
      Style      : Resolved_Style;
      Node       : Positive;
      Keep_Empty : Boolean := False)
   is
      Result  : Document_Layout renames C.Result.all;
      Box_W   : constant Pixel_Type := Width + Across (Insets);
      Box_H   : constant Pixel_Type := Height + Down (Insets);
      Outer_W : constant Pixel_Type := Margins.Left + Box_W + Margins.Right;
      Outer_H : constant Pixel_Type := Margins.Top + Box_H + Margins.Bottom;
      Wraps   : constant Boolean := Wrap_Allowed (Style);
      --  Its picture is its run's item, without edges or margins.
      Plain   : constant Boolean :=
        Insets = Zero_Edges and then Margins = Zero_Edges and then not Box_Paints (C, Style);
      A       : Atomic_Inline;
      From_X, From_Y : Pixel_Type;
   begin
      A.Links := Natural (Result.Links.Length);
      A.Absolutes := Natural (C.Absolutes.Length);
      Open_Atomic_Run (C, A, Node, Outer_W, Outer_H, Wraps, Href, Style);
      A.Links := Natural (Result.Links.Length);
      From_X := C.Flow.X;
      From_Y := Line_Top (C);
      if Plain then
         --  Its picture stands for the slot.
         if Keep_Empty or else Img /= Adi.Image.Null_Image_Handle then
            Result.Items.Replace_Element
              (A.Slot, Image_Item (C, Img, (From_X, From_Y, Box_W, Box_H), Style));
         end if;
         if Box_W > 0.0 and then Box_H > 0.0 then
            declare
               Link : constant Natural :=
                 Add_Link_Fragment (C, (From_X, From_Y, Box_W, Box_H), Href, Is_Unseen (Style));
               pragma Unreferenced (Link);
            begin
               null;
            end;
         end if;
      else
         Replaced_Items
           (C, Img, (From_X + Margins.Left, From_Y + Margins.Top, Box_W, Box_H), Insets,
            Href, Style, Keep_Empty);
      end if;
      --  Its baseline is its margin box's bottom (CSS 2.1 10.8.1); an
      --  img's box without its image, its content box's, as Chromium
      --  places the box it draws in its place.
      Close_Atomic_Run
        (C, A, Outer_W, Outer_H, From_X, From_Y,
         (if Keep_Empty and then Img = Adi.Image.Null_Image_Handle
          then Outer_H - Margins.Bottom - Insets.Bottom else Outer_H),
         Style, Wraps);
   end Add_Replaced_Run;

   procedure Add_Block_Image
     (C          : in out Layout_Context;
      Img        : Adi.Image.Image_Handle;
      Width      : Pixel_Type;
      Height     : Pixel_Type;
      Insets     : Edge_Pixels;
      Margins    : Edge_Pixels;
      Href       : String;
      Style      : Resolved_Style;
      Aligned    : Descendant_Align;
      Keep_Empty : Boolean := False)
   is
      Flow : Flow_State renames C.Flow;
      Y : Pixel_Type renames C.Flow.Y;
      M     : Edge_Pixels := Margins;
      Box_W : constant Pixel_Type := Width + Across (Insets);
      Box_H : constant Pixel_Type := Height + Down (Insets);
      Left  : Pixel_Type := Flow.Block_Left;
      Right : Pixel_Type := Flow.Block_Right;
      Geom  : Rectangle;
   begin
      if Has_Line_Content (C) or else Flow.Pending_Space then
         New_Line (C);
      end if;
      Clear_Floats (C, Style.Clear_Mode, M.Top);
      Collapse_Into (C, M.Top);
      Flush_Pending_Margin (C);

      --  Its margin box stays clear of floats (CSS 2.1 9.5).
      if not Adi.HTML_Floats.Is_Empty (Flow.Floats) then
         declare
            Top : Pixel_Type;
         begin
            Adi.HTML_Floats.Fit
              (Flow.Floats, Box_W + M.Left + M.Right, Box_H, Y,
               Flow.Block_Left, Flow.Block_Right, Top, Left, Right, C.View.all.Doc.Float_Steps);
            Y := Pixel_Type'Max (Y, Top);
         end;
      end if;

      --  An outside marker waiting for a line goes beside its top.
      Place_Markers_At_Top (C);

      Place_In_Width (C, Style, Right - Left, Box_W, M, Aligned);
      Geom := (X => Left + M.Left, Y => Y, Width => Box_W, Height => Box_H);
      Replaced_Items (C, Img, Geom, Insets, Href, Style, Keep_Empty);

      Flow.Extent :=
        Pixel_Type'Max (Flow.Extent, Geom.X + Box_W + M.Right + Flow.Right_Inset);
      Y := Y + Pixel_Type'Max (0.0, Box_H);
      Flow.X := Line_Start (C);
      Flow.Pending_Space := False;
      Set_Pending (C, M.Bottom);
   end Add_Block_Image;

   procedure Add_Horizontal_Rule (C : in out Layout_Context; Style : Resolved_Style; Aligned : Descendant_Align) is
      Result : Document_Layout renames C.Result.all;
      Block_Def_H : Pixel_Type renames C.Block_Def_H;
      Block_Left : Pixel_Type renames C.Flow.Block_Left;
      Y : Pixel_Type renames C.Flow.Y;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Margin_Edges : Edge_Pixels :=
        Resolve_Margin_Edges (C, Style.Margin, Style, Block_Width (C));
      Edges  : constant Edge_Pixels := Box_Insets (C, Style, Block_Width (C));
      Rule_H : Pixel_Type := 1.0;
      Rule_W : Pixel_Type;
      Claim  : Pixel_Type;
      Cap    : Pixel_Type;
      Sized  : Boolean;
      Rule_Geom : Rectangle;
   begin
      Size_Block_Width
        (C, Style, Block_Width (C), Block_Width (C), Across (Edges),
         Margin_Edges, Sized, Rule_W, Claim, Cap, Aligned => Aligned);

      if Has_Line_Content (C) or else Pending_Space then
         New_Line (C);
      end if;

      Clear_Floats (C, Style.Clear_Mode, Margin_Edges.Top);

      --  Collapse hr's top margin with anything pending (siblings or a
      --  transparent parent), then commit Y so the rule lands beneath
      --  the collapsed gap.
      Collapse_Into (C, Margin_Edges.Top);
      Flush_Pending_Margin (C);

      declare
         Decl_H : constant Pixel_Type :=
           Box_Px (C, Style.Height, Pixel_Type'Max (0.0, Block_Def_H), Style, Down (Edges));
      begin
         if Decl_H /= Pixel_Type'Last then
            Rule_H := Pixel_Type'Max (1.0, Decl_H);
         end if;
         --  Its border box holds its padding and border.
         Rule_H := Pixel_Type'Max (Rule_H, Down (Edges));
      end;

       Current_Line_H := Pixel_Type'Max (Current_Line_H, Rule_H);
       Rule_Geom :=
         (X      => Block_Left + Margin_Edges.Left,
          Y      => Y + (Current_Line_H - Rule_H) / 2.0,
          Width  => Rule_W,
          Height => Rule_H);

      declare
         It : Item := Make_Panel (Any_Part, Rule_Geom, 1);
      begin
         It.Has_Style_Override := True;
         It.Style_Override := Intern_Used (Panel_Style (Style, Border_Edges (C, Style)));
         Result.Items.Append (It);
      end;

      New_Line (C);

      --  Defer hr's bottom margin so it collapses with the next
      --  sibling or propagates outward through a transparent parent.
      Set_Pending (C, Margin_Edges.Bottom);
   end Add_Horizontal_Rule;

   procedure Add_Breakable_Word
     (C            : in out Layout_Context;
      Prefix, Word : String;
      Href         : String;
      Style        : Resolved_Style)
   is
      Self : Html_View renames C.View.all;
      Root_Font_Px : Pixel_Type renames C.Root_Font_Px;
      Content : Rectangle renames C.Content;
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      --  The last bytes of the pieces it may end with, its end last,
      --  found once: each piece starts after one of them.
      Ends  : Node_Index_Vectors.Vector;
      First : Integer := Word'First;
      Start : Positive;
      Lead  : Boolean := True;
      B     : Natural := Adi.Line_Breaks.Next_Break (Word, Word'First);
   begin
      while B /= 0 loop
         Ends.Append (B);
         B := Adi.Line_Breaks.Next_Break (Word (B + 1 .. Word'Last), B + 1);
      end loop;
      Ends.Append (Word'Last);
      Start := Ends.First_Index;

      while First <= Word'Last loop
         declare
            Head : constant String := (if Lead then Prefix else "");
            Room : constant Pixel_Type := Line_End (C) + Fit_Slack - X;
            Last : constant Positive := Ends.Last_Index;

            function Fits (Index : Positive) return Boolean is
              (Measure_Text
                 (C.View.all.Doc.all, Style, Joined (Head, Word (First .. Ends (Index))), Self.Content_Scale,
                  Root_Font_Px, Content.Width, Content.Height).Width <= Room);

            --  The longest piece that fits, else the shortest: pieces
            --  of twice the length are tried until one does not fit,
            --  then the gap is halved, so a piece costs measurements of
            --  about its own length rather than the rest of the word.
            Good  : Natural := 0;
            Bad   : Positive := Last + 1;
            Probe : Positive := Start;
            Step  : Positive := 1;
            Pick  : Positive := Start;
            Lo, Hi : Natural;
         begin
            loop
               if Fits (Probe) then
                  Good := Probe;
                  exit when Probe = Last;
                  Probe := Natural'Min (Last, Probe + Step);
                  Step := Step * 2;
               else
                  Bad := Probe;
                  exit;
               end if;
            end loop;
            if Good /= 0 then
               Pick := Good;
               Lo := Good + 1;
               Hi := Bad - 1;
               while Lo <= Hi loop
                  declare
                     Mid : constant Positive := (Lo + Hi) / 2;
                  begin
                     if Fits (Mid) then
                        Pick := Mid;
                        Lo := Mid + 1;
                     else
                        Hi := Mid - 1;
                     end if;
                  end;
               end loop;
            end if;

            Add_Text_Run
              (C, Joined (Head, Word (First .. Ends (Pick))), Href, Style,
               Space_Break => Head'Length > 0 and then Flow.Space_Breaks,
               Source      => First,
               Lead        => Head'Length);
            First := Ends (Pick) + 1;
            Start := Pick + 1;
            Lead := False;
         end;
      end loop;
   end Add_Breakable_Word;

   procedure Push_Path
     (C       : in out Layout_Context;
      State   : Element_State_Access;
      Element : Positive;
      Kind    : Path_Kind) is
   begin
      C.Path.Append (Path_Entry'(Kind => Kind, State => State, Element => Element, At_Kid => 0));
      State.Path_Index := Natural (C.Path.Last_Index);
   end Push_Path;

   procedure Path_At (C : in out Layout_Context; Kid : Positive) is
   begin
      C.Path.Reference (C.Path.Last_Index).At_Kid := Kid;
   end Path_At;

   procedure Pop_Path (C : in out Layout_Context; State : Element_State_Access) is
   begin
      if State /= null and then State.Path_Index > 0 then
         C.Path.Set_Length (Ada.Containers.Count_Type (State.Path_Index - 1));
         State.Path_Index := 0;
      end if;
   end Pop_Path;

   procedure Inline_Edges
     (C : Layout_Context; Style : Resolved_Style; Start_W, End_W : out Pixel_Type)
   is
      Of_W    : constant Pixel_Type := Block_Width (C);
      Margin  : constant Edge_Pixels := Resolve_Margin_Edges (C, Style.Margin, Style, Of_W);
      Border  : constant Edge_Pixels := Border_Edges (C, Style);
      Padding : constant Edge_Pixels := Resolve_Box_Edges (C, Style.Padding, Style, Of_W);
      Left    : constant Pixel_Type := Margin.Left + Border.Left + Padding.Left;
      Right   : constant Pixel_Type := Margin.Right + Border.Right + Padding.Right;
   begin
      Start_W := (if C.Flow.Current_Line_RTL then Right else Left);
      End_W := (if C.Flow.Current_Line_RTL then Left else Right);
   end Inline_Edges;

   function Glued_Width
     (C      : in out Layout_Context;
      Word   : String;
      Rest   : String;
      Style  : Resolved_Style;
      Source : Natural;
      Room   : Pixel_Type) return Pixel_Type
   is
      Self  : Html_View renames C.View.all;
      Acc   : Pixel_Type := 0.0;
      --  A space no line breaks at, before the next word.
      Space : Boolean := False;
      Done  : Boolean := False;
      --  The last character of the content so far, for Line_Breaks to
      --  tell whether a line may break after it at an element's edge.
      Last  : String (1 .. 4) := [others => ' '];
      Last_Length : Natural := 0;
      Top   : Glue_Frame_Access;

      procedure Keep_Last (Text : String) is
         I : constant Integer := UTF8.Character_Start (Text, Text'Last);
      begin
         Last_Length := Natural'Min (4, Text'Last - I + 1);
         Last (1 .. Last_Length) := Text (I .. I + Last_Length - 1);
      end Keep_Last;

      --  A line may break between the content so far and Text, glued to
      --  it across an element's edge, Text being in S.
      function Breaks_Before (Text : String; S : Resolved_Style) return Boolean is
      begin
         if Last_Length = 0 or else Text'Length = 0 or else not Wrap_Allowed (S) then
            return False;
         end if;
         declare
            First : constant Positive :=
              Natural'Min (Text'Length, UTF8.Sequence_Length (Text (Text'First)));
            Pair  : String (1 .. 8) := [others => ' '];
         begin
            Pair (1 .. Last_Length) := Last (1 .. Last_Length);
            Pair (Last_Length + 1 .. Last_Length + First) :=
              Text (Text'First .. Text'First + First - 1);
            return Adi.Line_Breaks.Next_Break (Pair (1 .. Last_Length + First), 1) = Last_Length;
         end;
      end Breaks_Before;

      procedure Add (Text : String; S : Resolved_Style) is
      begin
         Acc := Acc
           + Measure_Text
               (C.View.all.Doc.all, S, Text, Self.Content_Scale, C.Root_Font_Px, C.Content.Width,
                C.Content.Height).Width;
         Done := Done or else Acc > Room;
         Keep_Last (Text);
      end Add;

      --  Text, in S, up to where a line may break: as Process_Text_Node
      --  lays it out.
      procedure Scan (Text : String; S : Resolved_Style) is
         I : Integer := Text'First;
         J : Integer;
      begin
         while I <= Text'Last and then not Done loop
            if S.White_Space = WS_Pre then
               J := I;
               while J <= Text'Last and then Text (J) not in ASCII.LF | ASCII.CR loop
                  J := J + 1;
               end loop;
               if Breaks_Before (Text (I .. J - 1), S) then
                  Done := True;
               elsif J > I then
                  Add (Text (I .. J - 1), S);
               end if;
               Done := Done or else J <= Text'Last;
               I := J;
            elsif Is_Whitespace (Text (I)) then
               if Wrap_Allowed (S) or else S.White_Space not in WS_Normal | WS_Nowrap then
                  Done := True;
               else
                  Space := True;
                  I := I + 1;
               end if;
            else
               J := I;
               while J <= Text'Last and then not Is_Whitespace (Text (J)) loop
                  J := J + 1;
               end loop;
               declare
                  Piece : String renames Text (I .. J - 1);
                  Cut   : constant Natural :=
                    (if Wrap_Allowed (S) then Adi.Line_Breaks.Next_Break (Piece, Piece'First)
                     else 0);
                  Lead  : constant String := (if Space then " " else "");
               begin
                  if not Space and then Breaks_Before (Piece, S) then
                     Done := True;
                  elsif Cut in Piece'First .. Piece'Last - 1 then
                     Add (Joined (Lead, Piece (Piece'First .. Cut)), S);
                     Done := True;
                  else
                     Add (Joined (Lead, Piece), S);
                  end if;
               end;
               Space := False;
               I := J;
            end if;
         end loop;
      end Scan;

      --  Element Kid, a child taking Parent's style, as Begin_Element
      --  takes it: entered, passed over, or the end of the content. Its
      --  style is made where its frame keeps it.
      procedure Open_Kid (Kid : Positive; Parent : Resolved_Style) with No_Inline;

      procedure Open_Kid (Kid : Positive; Parent : Resolved_Style) is
         F       : Glue_Frame_Access := new Glue_Frame;
         Start_W : Pixel_Type := 0.0;
      begin
         F.Style := Element_Style (C, Kid, Parent);
         declare
            Display_Set : constant Boolean := Cascaded (Self, Kid, Prop_Display) = Valued;
            Tag : constant String := To_String (Self.Doc.Nodes (Kid).Tag_Name);
         begin
            if F.Style.Display = Display_Contents then
               null;
            elsif F.Style.Display = Display_None
              or else F.Style.Position in Absolute | Fixed
              or else F.Style.Float_Mode /= Float_None
            then
               Free (F);
               return;
            elsif Tag = "img" or else Tag = "svg" or else Tag = "hr"
              or else Is_Atomic_Inline (Tag, Display_Set, F.Style)
              or else Is_Block_Element (Tag, Display_Set, F.Style)
            then
               Done := True;
               Free (F);
               return;
            else
               Inline_Edges (C, F.Style, Start_W, F.End_W);
               Acc := Acc + Start_W;
               Done := Acc > Room;
            end if;
         end;
         F.Kids := Kids_Of (Self, Kid);
         F.Up := Top;
         Top := F;
      exception
         when others =>
            Free (F);
            raise;
      end Open_Kid;

      --  Kid, a child taking Parent's style: its text, a forced break, or
      --  an element.
      procedure Enter (Kid : Positive; Parent : Resolved_Style) is
      begin
         case Self.Doc.Nodes (Kid).Kind is
            when Text_Node =>
               Scan (To_String (Self.Doc.Nodes (Kid).Text), Parent);
            when Break_Node =>
               Done := True;
            when Element_Node =>
               Open_Kid (Kid, Parent);
         end case;
      end Enter;

      --  The elements entered, to their ends.
      procedure Drain is
      begin
         while not Done and then Top /= null loop
            if Top.Next > Kid_Count (Top.Kids) then
               Acc := Acc + Top.End_W;
               Done := Acc > Room;
               declare
                  Up : constant Glue_Frame_Access := Top.Up;
               begin
                  Free (Top);
                  Top := Up;
               end;
            else
               declare
                  Inside : constant Glue_Frame_Access := Top;
                  K      : constant Natural := Kid (Self, Inside.Kids, Inside.Next);
               begin
                  Inside.Next := Inside.Next + 1;
                  if K > 0 then
                     Enter (K, Inside.Style);
                  end if;
               end;
            end if;
         end loop;
      end Drain;

      procedure Free_All is
      begin
         while Top /= null loop
            declare
               Up : constant Glue_Frame_Access := Top.Up;
            begin
               Free (Top);
               Top := Up;
            end;
         end loop;
      end Free_All;

      P     : Natural := Natural (C.Path.Length);
      Child : Natural := Source;
   begin
      if Word'Length > 0 then
         Keep_Last (Word);
      end if;
      Scan (Rest, Style);

      --  Out through the open elements, each checked to hold the one
      --  before: a walk the path does not follow ends the lookahead.
      while not Done and then Child /= 0 and then P > 0 loop
         declare
            En       : constant Path_Entry := C.Path (P);
            Last_Kid : constant Natural := Natural (En.State.N.Children.Length);
            End_W, Start_W : Pixel_Type;
         begin
            exit when En.At_Kid not in 1 .. Last_Kid
              or else En.State.N.Children (En.At_Kid) /= Child;
            for K in En.At_Kid + 1 .. Last_Kid loop
               exit when Done;
               if En.State.N.Children (K) > 0 then
                  Enter (En.State.N.Children (K), En.State.Style);
                  Drain;
               end if;
            end loop;
            exit when Done or else En.Kind = Path_Block;
            if En.Kind = Path_Inline then
               Inline_Edges (C, En.State.Style, Start_W, End_W);
               Acc := Acc + End_W;
               Done := Acc > Room;
            end if;
            Child := En.Element;
            P := P - 1;
         end;
      end loop;
      Free_All;
      return Acc;
   exception
      when others =>
         Free_All;
         raise;
   end Glued_Width;

   function Glued_Overflows
     (C           : in out Layout_Context;
      Text        : String;
      Start, Stop : Positive;
      Style       : Resolved_Style) return Boolean
   is
      Self   : Html_View renames C.View.all;
      Word   : String renames Text (Start .. Stop - 1);
      Source : constant Natural := C.Bidi_Source;

      --  The text node is the last child of the block it is in.
      function Ends_Block return Boolean is
        (Source /= 0 and then not C.Path.Is_Empty
         and then C.Path.Last_Element.Kind = Path_Block
         and then C.Path.Last_Element.At_Kid
                  = Natural (C.Path.Last_Element.State.N.Children.Length)
         and then C.Path.Last_Element.State.N.Children (C.Path.Last_Element.At_Kid) = Source);
   begin
      --  Lines do not wrap at a max-content width; a word that may break
      --  between its characters breaks as it goes; pre-line text is laid
      --  out a line at a time. Nothing is glued to a word that a space
      --  where lines wrap follows, or the end of its block; and a run
      --  where lines wrap that does not fit wraps by itself.
      if C.Flow.Sizing = Max_Content_Sizing
        or else Style.White_Space = WS_Pre_Line
        or else (Wrap_Allowed (Style)
                 and then (Adi.Line_Breaks.Has_Break (Word)
                           or else Stop <= Text'Last
                           or else Ends_Block))
      then
         return False;
      end if;
      declare
         Room : constant Pixel_Type :=
           Line_End (C) + Fit_Slack - C.Flow.X
           - Measure_Text
               (C.View.all.Doc.all, Style, Joined ((if C.Flow.Pending_Space then " " else ""), Word),
                Self.Content_Scale, C.Root_Font_Px, C.Content.Width, C.Content.Height).Width;
      begin
         return Room < 0.0
           or else Glued_Width (C, Word, Text (Stop .. Text'Last), Style, Source, Room) > Room;
      end;
   end Glued_Overflows;

   procedure Text_Widths
     (C            : Layout_Context;
      Text         : String;
      Style        : Resolved_Style;
      Min_W, Max_W : out Pixel_Type)
   is
      Self  : Html_View renames C.View.all;
      Wraps : constant Boolean := Wrap_Allowed (Style);

      function Width (S : String) return Pixel_Type is
        (Measure_Text (C.View.all.Doc.all, Style, S, Self.Content_Scale, C.Root_Font_Px,
                       C.Content.Width, C.Content.Height).Width);

      --  T's words on one line, each run as Process_Collapsed_Text adds
      --  it at no width limit; and its pieces as it adds them on lines
      --  of no width.
      procedure Collapsed (T : String) is
         Line  : Pixel_Type := 0.0;
         Start : Integer := T'First;
         Stop  : Integer;
         First : Boolean := True;
      begin
         while Start <= T'Last loop
            if Is_Whitespace (T (Start)) then
               Start := Start + 1;
            else
               Stop := Start;
               while Stop <= T'Last and then not Is_Whitespace (T (Stop)) loop
                  Stop := Stop + 1;
               end loop;
               declare
                  Word  : String renames T (Start .. Stop - 1);
                  Run_W : constant Pixel_Type := Width (Joined ((if First then "" else " "), Word));
               begin
                  Line := Line + Run_W;
                  if Wraps and then Adi.Line_Breaks.Has_Break (Word) then
                     declare
                        From : Positive := Word'First;
                        B    : Natural := Adi.Line_Breaks.Next_Break (Word, Word'First);
                     begin
                        loop
                           declare
                              Last : constant Positive := (if B = 0 then Word'Last else B);
                           begin
                              Min_W := Pixel_Type'Max (Min_W, Width (Word (From .. Last)));
                              exit when Last >= Word'Last;
                              From := Last + 1;
                              B := Adi.Line_Breaks.Next_Break (Word (From .. Word'Last), From);
                           end;
                        end loop;
                     end;
                  elsif Wraps then
                     Min_W := Pixel_Type'Max (Min_W, (if First then Run_W else Width (Word)));
                  end if;
                  First := False;
               end;
               Start := Stop;
            end if;
         end loop;
         Max_W := Pixel_Type'Max (Max_W, Line);
         if not Wraps then
            Min_W := Pixel_Type'Max (Min_W, Line);
         end if;
      end Collapsed;
   begin
      Min_W := 0.0;
      Max_W := 0.0;
      case Style.White_Space is
         when WS_Pre | WS_Pre_Wrap | WS_Pre_Line =>
            declare
               From : Positive := Text'First;

               procedure Add_To (Last : Natural) is
               begin
                  if Style.White_Space = WS_Pre_Line then
                     Collapsed (Text (From .. Last));
                  elsif From <= Last then
                     Max_W := Pixel_Type'Max (Max_W, Width (Text (From .. Last)));
                     Min_W := Max_W;
                  end if;
               end Add_To;
            begin
               for I in Text'Range loop
                  if I >= From and then Newline_At (Text, I) > 0 then
                     Add_To (I - 1);
                     From := I + Newline_At (Text, I);
                  end if;
               end loop;
               Add_To (Text'Last);
            end;
         when others =>
            Collapsed (Text);
      end case;
   end Text_Widths;

   procedure Process_Collapsed_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style)
   is
      Flow : Flow_State renames C.Flow;
      Bidi_Source : Natural renames C.Bidi_Source;
      Pending_Space : Boolean renames C.Flow.Pending_Space;
      Start : Integer := Text'First;
      Stop  : Integer := Text'First;
   begin
      while Start <= Text'Last loop
         if Is_Whitespace (Text (Start)) then
            --  Only latch a pending space when there is real preceding
            --  inline content. Inter-block indentation/newlines must not
            --  set this flag, otherwise block-enter would call New_Line (C)
            --  and bump Y by a line height for nothing.
            if Has_Line_Content (C) and then not Flow.Ends_In_Space then
               if not Pending_Space and then Flow.Bidi_Block then
                  declare
                     Para : Bidi_Level;
                     Lv   : constant Integer := Stored_Level (C, Bidi_Source, Start, Para);
                  begin
                     Flow.Space_Level :=
                       (if Lv >= 0 then Bidi_Level (Lv) else Flow.Bidi_Para);
                  end;
               end if;
               Pending_Space := True;
               if Flow.Space_At.Node = 0 and then Is_Recorded (C, Bidi_Source, Style) then
                  Flow.Space_At := (Bidi_Source, Start);
               end if;
               Flow.Space_Breaks := Wrap_Allowed (Style);
            end if;
            Start := Start + 1;
         else
            Stop := Start;
            while Stop <= Text'Last and then not Is_Whitespace (Text (Stop)) loop
               Stop := Stop + 1;
            end loop;

            --  At a break opportunity, the line breaks unless the word
            --  fits with all that is glued to it.
            if Has_Line_Content (C)
              and then ((Pending_Space and then Flow.Space_Breaks)
                        or else (Flow.Break_Next
                                 and then not (After_Atomic (C)
                                               and then Adi.Line_Breaks.Glues_Atomic
                                                          (Text (Start .. Stop - 1), Before => False))))
              and then Glued_Overflows (C, Text, Start, Stop, Style)
            then
               Wrap_Line (C);
            end if;

            declare
               Prefix : constant String :=
                 (if Pending_Space and then Has_Line_Content (C) then " " else "");
               Word : String renames Text (Start .. Stop - 1);
            begin
               if Wrap_Allowed (Style) and then Adi.Line_Breaks.Has_Break (Word) then
                  Add_Breakable_Word (C, Prefix, Word, Href, Style);
               else
                  Add_Text_Run
                    (C, Joined (Prefix, Word), Href, Style,
                     Space_Break => Prefix'Length > 0 and then Flow.Space_Breaks,
                     Source      => Word'First,
                     Lead        => Prefix'Length);
               end if;
            end;

            Pending_Space := False;
            Start := Stop;
         end if;
      end loop;
   end Process_Collapsed_Text;

   procedure Forced_Break (C : in out Layout_Context; At_Place : Text_Position; Style : Resolved_Style) is
      Flow : Flow_State renames C.Flow;
   begin
      if Is_Recorded (C, At_Place.Node, Style) then
         C.Result.Runs.Append (Text_Run'(Start => At_Place, Length => 0, Kind => Line_Break));
      end if;
      Flush_Pending_Margin (C);
      if not Flow.Pending_Markers.Is_Empty then
         Place_Pending_Markers (C);
      end if;
      New_Line (C);
   end Forced_Break;

   procedure Process_Pre_Text
     (C     : in out Layout_Context;
      Text  : String;
      Href  : String;
      Style : Resolved_Style)
   is
      --  Where the text not yet added starts.
      From : Positive := Text'First;

      procedure Add_To (Last : Natural) is
      begin
         if Style.White_Space = WS_Pre_Line then
            Process_Collapsed_Text (C, Text (From .. Last), Href, Style);
         else
            Add_Text_Run (C, Text (From .. Last), Href, Style, Source => From);
            C.Flow.Pending_Space := False;
         end if;
      end Add_To;
   begin
      for I in Text'Range loop
         if I >= From and then Newline_At (Text, I) > 0 then
            Add_To (I - 1);
            --  A rendered newline is real content, like <br>.
            Forced_Break (C, (C.Bidi_Source, I), Style);
            From := I + Newline_At (Text, I);
         end if;
      end loop;
      Add_To (Text'Last);
   end Process_Pre_Text;

   procedure Place_Markers_At_Top (C : in out Layout_Context) is
      Flow : Flow_State renames C.Flow;
      X : Pixel_Type renames C.Flow.X;
      Line_Base_H : Pixel_Type renames C.Flow.Line_Base_H;
      Line_Base_Ascent : Pixel_Type renames C.Flow.Line_Base_Ascent;
      Line_Base_Descent : Pixel_Type renames C.Flow.Line_Base_Descent;
      Current_Line_H : Pixel_Type renames C.Flow.Current_Line_H;
      Current_Line_Ascent : Pixel_Type renames C.Flow.Current_Line_Ascent;
      Current_Line_Descent : Pixel_Type renames C.Flow.Current_Line_Descent;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
   begin
      if Flow.Pending_Markers.Is_Empty then
         return;
      end if;
      Place_Pending_Markers (C);
      Finalize_Line (C);
      Line_Runs.Clear;
      X := Line_Start (C);
      Current_Line_H := Line_Base_H;
      Current_Line_Ascent := Line_Base_Ascent;
      Current_Line_Descent := Line_Base_Descent;
   end Place_Markers_At_Top;

   procedure Mark_Isolate (C : in out Layout_Context; Element : Natural; Closing : Boolean) is
      Flow : Flow_State renames C.Flow;
      Bidi_Nodes : Bidi_Node_Vectors.Vector renames C.Bidi_Nodes;
      Bidi_Store : Level_Byte_Vectors.Vector renames C.Bidi_Store;
      Line_Runs : Line_Run_Vectors.Vector renames C.Flow.Line_Runs;
      At_Index : Natural := 0;
   begin
      if Flow.Bidi_Block and then Element /= 0
        and then Element <= Natural (Bidi_Nodes.Length)
        and then Bidi_Nodes (Element).Close_At /= 0
      then
         At_Index := (if Closing then Bidi_Nodes (Element).Close_At
                      else Bidi_Nodes (Element).First);
      end if;
      if At_Index /= 0 and then At_Index <= Natural (Bidi_Store.Length) then
         Flow.Line_Marks.Append
           (Line_Mark'(Run_Pos => Natural (Line_Runs.Length),
                       Seq     => Flow.Line_Seq,
                       Level   => Bidi_Level (Bidi_Store (At_Index) mod Bidi_RTL_Para)));
         Flow.Line_Seq := Flow.Line_Seq + 1;
         --  A mark between two runs of one level can part them: the
         --  boxes around it keep an item more for what comes next.
         for B of Flow.Open_Boxes loop
            B.Slot_Level := Integer'First;
         end loop;
      end if;
   end Mark_Isolate;

end Adi.Widget.Html_View.Lines;
