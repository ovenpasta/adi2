--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Core;       use Adi.Core;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Grid_Areas;
with Adi.Grid_Lines;

package Adi.Layout_Util is

   Default_Root_Font_Size_Px : constant Pixel_Type :=
     Pixel_Type (Default_Font_Size.Amount);

   procedure Set_Active_DIP_Scale (Scale : Pixel_Type);
   function Get_Active_DIP_Scale return Pixel_Type;

   --  Active user UI scale applied on top of the OS DIP scale for logical
   --  layout units such as dp/dip.
   procedure Set_Active_UI_Scale (Scale : Pixel_Type);
   function Get_Active_UI_Scale return Pixel_Type;

   --  Active user text scale applied when a length is used as a font size.
   procedure Set_Active_Text_Scale (Scale : Pixel_Type);
   function Get_Active_Text_Scale return Pixel_Type;

   --  Active root font size used by Length_To_Px for Root_Em units when
   --  explicit root font size is not provided at call sites.
   procedure Set_Active_Root_Font_Size (Size : Pixel_Type);
   function Get_Active_Root_Font_Size return Pixel_Type;

   --  Active viewport size used by Length_To_Px for vw/vh units when
   --  explicit viewport dimensions are not provided at call sites.
   procedure Set_Active_Viewport_Size
     (Width  : Pixel_Type;
      Height : Pixel_Type);
   function Get_Active_Viewport_Width return Pixel_Type;
   function Get_Active_Viewport_Height return Pixel_Type;

   procedure Set_Px_Maps_To_Dip (Enabled : Boolean);
   function  Get_Px_Maps_To_Dip return Boolean;

   --  Build a Length_Value that, when passed through Length_To_Px, yields
   --  exactly P pixels regardless of the Px_Maps_To_Dip toggle and current
   --  DIP / UI scales. Use this when a widget has already resolved a length
   --  to its final pixel value and needs to store that value in a
   --  Length_Value field (e.g. Style_Override.Font_Size) that will be
   --  re-resolved later by the rendering pipeline.
   function Pixels_As_Length (P : Pixel_Type) return CSS_Styles.Length_Value;


   -------------------------------------------------
   -- Alignment Types
   -------------------------------------------------

   type H_Alignment is (H_Left, H_Center, H_Right, H_Stretch);
   type V_Alignment is (V_Top, V_Middle, V_Bottom, V_Stretch);

   -------------------------------------------------
   -- Edge/Box Pixel Extraction
   -------------------------------------------------

   type Edge_Pixels is record
      Top, Right, Bottom, Left : Pixel_Type;
   end record;

   Zero_Edges : constant Edge_Pixels := (0.0, 0.0, 0.0, 0.0);

   function Get_Padding_Px (Style : Resolved_Style) return Edge_Pixels;
   function Get_Margin_Px (Style : Resolved_Style) return Edge_Pixels;
   function Get_Border_Width_Px (Style : Resolved_Style) return Edge_Pixels;

   --  Padding and border widths: no edge is less than nothing.
   function Box_To_Pixels (B : CSS_Box_Value) return Edge_Pixels;
   function Border_To_Pixels (B : Border_Width_Value) return Edge_Pixels;

   -------------------------------------------------
   -- Content Box Calculation
   -------------------------------------------------

   --  Outer less padding and border, no less than nothing on either axis
   --  (CSS Sizing 3, 3.3): its start edge stands where they are the larger.
   function Content_Box (Outer : Rectangle;
                         Style : Resolved_Style) return Rectangle
     with Post => Content_Box'Result.Width >= 0.0
                  and then Content_Box'Result.Height >= 0.0;

   --  Outer less padding alone, floored the same way.
   function Padding_Box (Outer : Rectangle;
                         Style : Resolved_Style) return Rectangle;

   --  Content with padding and border around it. A content size less than
   --  nothing, as negative margins can sum to, counts as nothing.
   function Outer_Size (Content : Size_2D;
                        Style   : Resolved_Style) return Size_2D;

   --  The same two from padding and border already in pixels, for a
   --  caller that read them before a call its style does not stand
   --  across.
   function Content_Box (Outer           : Rectangle;
                         Padding, Border : Edge_Pixels) return Rectangle
     with Post => Content_Box'Result.Width >= 0.0
                  and then Content_Box'Result.Height >= 0.0;
   function Outer_Size (Content         : Size_2D;
                        Padding, Border : Edge_Pixels) return Size_2D;

   --  R less Edges, its width and height no less than nothing.
   function Shrink (R : Rectangle; Edges : Edge_Pixels) return Rectangle;

   function Expand (R : Rectangle; Edges : Edge_Pixels) return Rectangle;

   -------------------------------------------------
   -- Rectangle Alignment
   -------------------------------------------------

   function Align_In (Container : Rectangle;
                      Item_Size : Size_2D;
                      H : H_Alignment := H_Left;
                      V : V_Alignment := V_Top) return Rectangle;

   --  Clamp preferred size between min/max and center within container.
   function Clamp_And_Center
     (Container : Rectangle;
      Preferred : Size_2D;
      Min_Size  : Size_2D;
      Max_Size  : Size_2D) return Rectangle;

   --  start and end follow Direction: start is H_Right in rtl.
   function Align_H_From_CSS
     (Align     : Text_Align_Value;
      Direction : Direction_Value := Dir_LTR) return H_Alignment;

   function Align_V_From_CSS (Align : Vertical_Align_Value) return V_Alignment;

   -------------------------------------------------
   -- Icon + Text Layout
   -------------------------------------------------

   type Icon_Position is (Icon_Left, Icon_Right, Icon_Top, Icon_Bottom, Icon_Only);

   type Icon_Text_Rects is record
      Icon_Rect : Rectangle;
      Text_Rect : Rectangle;
      Has_Icon  : Boolean;
      Has_Text  : Boolean;
   end record;

   function Layout_Icon_Text (
      Container   : Rectangle;
      Icon_Size   : Size_2D;
      Has_Icon    : Boolean;
      Has_Text    : Boolean;
      Position    : Icon_Position := Icon_Left;
      Gap         : Pixel_Type := 8.0;
      Icon_V_Align : V_Alignment := V_Middle) return Icon_Text_Rects;

   -------------------------------------------------
   -- Stack/Flow Layout
   -------------------------------------------------

   type Stack_Direction is (Dir_Horizontal, Dir_Vertical);

   function Stack_Position (
      Container   : Rectangle;
      Item_Index  : Natural;        --  0-based
      Item_Count  : Positive;
      Item_Size   : Size_2D;
      Direction   : Stack_Direction;
      Gap         : Pixel_Type := 0.0;
      Main_Align  : H_Alignment := H_Left;   --  Along main axis
      Cross_Align : V_Alignment := V_Top) return Rectangle;

   function Stack_Total_Size (
      Item_Count : Positive;
      Item_Size  : Size_2D;
      Direction  : Stack_Direction;
      Gap        : Pixel_Type := 0.0) return Size_2D;

   -------------------------------------------------
   -- Flex-like Distribution
   -------------------------------------------------

   type Flex_Item_Info is record
      Min_Size   : Pixel_Type := 0.0;
      Max_Size   : Pixel_Type := Pixel_Type'Last;
      Flex_Grow  : Float := 0.0;
      Flex_Shrink : Float := 1.0;
   end record;

   type Flex_Item_Array is array (Positive range <>) of Flex_Item_Info;
   type Pixel_Array is array (Positive range <>) of Pixel_Type;

   function Distribute_Flex (
      Available   : Pixel_Type;
      Items       : Flex_Item_Array;
      Gap         : Pixel_Type := 0.0) return Pixel_Array;

   -------------------------------------------------
   -- Utility
   -------------------------------------------------

   function Length_To_Px (L : CSS_Styles.Length_Value;
                           Container_Size : Pixel_Type := 0.0;
                           Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
                           Root_Font_Size : Pixel_Type := 0.0;
                           Viewport_Width : Pixel_Type := 0.0;
                           Viewport_Height : Pixel_Type := 0.0)
       return Pixel_Type;

   --  Convert a font size to pixels, applying the active text scale; one
   --  that comes out negative is zero.
   function Font_Length_To_Px
     (L : CSS_Styles.Length_Value;
      Container_Size : Pixel_Type := 0.0;
      Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size : Pixel_Type := 0.0;
      Viewport_Width : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0)
      return Pixel_Type
     with Post => Font_Length_To_Px'Result >= 0.0;

   --  Convert Inset_Value to pixels; Auto yields 0.0
   function Inset_To_Px (V : CSS_Styles.Inset_Value;
                          Container_Size : Pixel_Type := 0.0)
       return Pixel_Type;

   --  A width, height, or a minimum or maximum of one: auto and the
   --  content keywords yield 0.0, and so does a calc() or percentage
   --  that comes out negative (CSS Values 4, 10.12).
   function Size_To_Px (S : Size_Value;
                         Container_Size : Pixel_Type := 0.0;
                         Font_Size : Pixel_Type := Default_Root_Font_Size_Px;
                         Root_Font_Size : Pixel_Type := 0.0;
                         Viewport_Width : Pixel_Type := 0.0;
                         Viewport_Height : Pixel_Type := 0.0)
       return Pixel_Type
     with Post => Size_To_Px'Result >= 0.0;

   --  Resolve Border_Radius_Value to per-corner pixel values, properly
   --  routing each corner Length_Value through Length_To_Px so px ↔ dp
   --  mapping and DIP scaling are honoured.  The plain
   --  Adi.CSS_Styles.Get_Border_Radius_Px returns raw .Amount values and
   --  bypasses unit handling — use this instead for any geometry-aware
   --  rendering or layout calculation.
   function Resolve_Border_Radius_Px
     (R : CSS_Styles.Border_Radius_Value;
      Container_Width  : Pixel_Type := 0.0;
      Container_Height : Pixel_Type := 0.0;
      Font_Size        : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size   : Pixel_Type := 0.0;
      Viewport_Width   : Pixel_Type := 0.0;
      Viewport_Height  : Pixel_Type := 0.0)
      return CSS_Styles.Corner_Pixels;

-------------------------------------------------
   -- Flex Layout Types
   -------------------------------------------------

   --  What flex lays out of each alignment property. Make_Flex_Context
   --  reads normal and stretch as the start in justify-content, left and
   --  right as the side they are in a row and the top in a column, and
   --  normal as stretch in align-items and align-content.
   subtype Flex_Justify is Justify_Content_Value range Flex_Start .. Space_Evenly;
   subtype Flex_Align is Align_Items_Value range Self_Start .. Stretch;
   subtype Flex_Lines is Align_Content_Value range Flex_Start .. Stretch;

   --  How an item whose align-self is Self sits in a container whose
   --  align-items is Items (CSS Box Alignment 3 6.1, 6.4). Swapped: the
   --  item's own direction starts where the container's ends.
   function Used_Align_Self
     (Self : Align_Self_Value; Items : Align_Items_Value; Swapped : Boolean)
      return Align_Self_Value
     with Post => Used_Align_Self'Result not in Auto | Self_Start | Self_End;

   --  The same of justify-self and justify-items, for an item of
   --  direction Own in a container of direction Outer. A baseline is the
   --  side it falls back to.
   function Used_Justify_Self
     (Self, Items : Justify_Value; Own, Outer : Direction_Value) return Align_Self_Value
     with Post => Used_Justify_Self'Result in Normal | Stretch | Center | Flex_Start | Flex_End;

   --  Where the first of Count things starts and what goes between two,
   --  the space they leave shared out as How has it (CSS Box Alignment 3
   --  5.1). Past Free, only the distributing values keep to the start.
   procedure Distribute
     (How            : Justify_Content_Value;
      Free           : Pixel_Type;
      Count          : Natural;
      Start, Between : out Pixel_Type);

   --  How, left and right as the start or the end; Left_First: the axis
   --  starts at the left.
   function Sided (How : Justify_Content_Value; Left_First : Boolean)
     return Justify_Content_Value is
     (case How is
         when Justify_Left  => (if Left_First then Flex_Start else Flex_End),
         when Justify_Right => (if Left_First then Flex_End else Flex_Start),
         when others        => How);

   function To_Justify (A : Align_Content_Value) return Justify_Content_Value is
     (case A is
         when Normal        => Normal,
         when Stretch       => Stretch,
         when Flex_Start    => Flex_Start,
         when Flex_End      => Flex_End,
         when Center        => Center,
         when Space_Between => Space_Between,
         when Space_Around  => Space_Around,
         when Space_Evenly  => Space_Evenly);

   type Flex_Layout_Context is record
      Container       : Rectangle;
      Direction       : Flex_Direction_Value;
      Wrap            : Flex_Wrap_Value;
      Justify_Content : Flex_Justify;
      Align_Items     : Flex_Align;
      Align_Content   : Flex_Lines;
      --  Named by axis, not by CSS longhand: on a row the main gap is
      --  column-gap and the cross gap is row-gap, and on a column they
      --  swap. Get_Main_Gap and Get_Cross_Gap do that mapping.
      Main_Gap        : Pixel_Type;
      Cross_Gap       : Pixel_Type;
      --  The container's `direction`. In rtl the inline axis runs from
      --  the right: a row's main-start, and a column's cross-start, is
      --  the right edge, and the margin on that side is the starting
      --  one.
      Inline_Direction : Direction_Value := Dir_LTR;
   end record;

   type Flex_Child_Info is record
      --  Input properties
      Flex_Grow    : Float := 0.0;
      Flex_Shrink  : Float := 1.0;
      Flex_Basis   : Pixel_Type := 0.0;  -- Resolved to pixels

      --  Set when Flex_Basis is a declared zero. A non-zero basis is
      --  self-evidently declared, so only zero is ambiguous: `flex-basis:
      --  0` and "no basis given" are the same pixel value and nothing
      --  else can tell them apart.
      Basis_Is_Definite : Boolean := False;

      Align_Self   : Align_Self_Value := Auto;
      --  The child's own `direction`, for self-start and self-end.
      Inline_Direction : Direction_Value := Dir_LTR;

      --  Size constraints
      Min_Main     : Pixel_Type := 0.0;
      Max_Main     : Pixel_Type := Pixel_Type'Last;
      Min_Cross    : Pixel_Type := 0.0;
      Max_Cross    : Pixel_Type := Pixel_Type'Last;
      --  What Max_Main leaves of the content's automatic minimum.
      Cap_Main     : Pixel_Type := Pixel_Type'Last;

      --  Content/preferred sizes
      Content_Main  : Pixel_Type := 0.0;
      Content_Cross : Pixel_Type := 0.0;

      --  Whether Content_Cross came from a declared size rather than the
      --  child's content. Stretch fills the line only for items that left
      --  their cross size to the layout.
      Cross_Is_Definite : Boolean := False;

      --  Margins; an auto side is zero in Margin and 1.0 in Auto_Margin,
      --  the parts of the free space it takes (CSS Flexbox 8.1).
      Margin      : Edge_Pixels := Zero_Edges;
      Auto_Margin : Edge_Pixels := Zero_Edges;

      --  Its padding and border along the main axis, which its share of a
      --  shrinking line leaves out (CSS Flexbox 9.7).
      Main_Insets : Pixel_Type := 0.0;

      --  Output (computed by layout)
      Computed_Main  : Pixel_Type := 0.0;
      Computed_Cross : Pixel_Type := 0.0;
      Computed_Pos_Main  : Pixel_Type := 0.0;
      Computed_Pos_Cross : Pixel_Type := 0.0;
   end record;

   type Flex_Child_Info_Array is array (Positive range <>) of Flex_Child_Info;
   type Flex_Child_Info_Access is access all Flex_Child_Info_Array;

   type Rectangle_Array is array (Positive range <>) of Rectangle;
   type Rectangle_Array_Access is access all Rectangle_Array;

   -------------------------------------------------
   -- Flex Layout Functions
   -------------------------------------------------

   --  One line's extent in the item array. Items keep their order, so a
   --  line is always a contiguous run of them.
   type Flex_Line_Range is record
      First, Last : Natural := 0;
   end record;
   type Flex_Line_Array is array (Positive range <>) of Flex_Line_Range;

   --  Partition items into lines at the points where the next item no
   --  longer fits the container's main size. A line always takes at
   --  least one item, so an item larger than the container overflows its
   --  own line rather than opening an empty one ahead of itself.
   --
   --  Lines must have room for one entry per item; Count says how many
   --  were used. No_Wrap always yields a single line.
   procedure Form_Flex_Lines
     (Container_Main : Pixel_Type;
      Main_Gap       : Pixel_Type;
      Direction      : Flex_Direction_Value;
      Wrap           : Flex_Wrap_Value;
      Children       : Flex_Child_Info_Array;
      Lines          : out Flex_Line_Array;
      Count          : out Natural);

   --  The main size an item asks for before any growing or shrinking:
   --  its flex base clamped to its own limits. Line formation packs by
   --  this, and the distribution measures the line against it to decide
   --  whether to grow or shrink, so the two agree on how much room the
   --  line was asked for. An item that can still flex then starts from
   --  its bare base, which is where its share is reckoned from.
   function Hypothetical_Main_Size (Child : Flex_Child_Info) return Pixel_Type;

   --  Resolve main-axis sizes only: flex bases, free space, and the
   --  grow/shrink distribution. Cross sizing and positioning are left
   --  alone, so a caller measuring a row can ask what width each child
   --  will get without stretch contaminating the answer.
   procedure Distribute_Main_Sizes
     (Container_Main : Pixel_Type;
      Main_Gap       : Pixel_Type;
      Direction      : Flex_Direction_Value;
      Children       : in out Flex_Child_Info_Array);

   procedure Compute_Flex_Layout(
      Context   : Flex_Layout_Context;
      Children  : in out Flex_Child_Info_Array);

   function Flex_To_Rectangles(
      Context  : Flex_Layout_Context;
      Children : Flex_Child_Info_Array) return Rectangle_Array;

   --  Gap extraction helpers; a gap is no less than nothing.
   function Get_Row_Gap(G : Gap_Value) return Pixel_Type;
   function Get_Column_Gap(G : Gap_Value) return Pixel_Type;
   function Get_Main_Gap(G : Gap_Value; Dir : Flex_Direction_Value) return Pixel_Type;
   function Get_Cross_Gap(G : Gap_Value; Dir : Flex_Direction_Value) return Pixel_Type;

   --  Axis helpers
   function Is_Row_Direction(Dir : Flex_Direction_Value) return Boolean;
   function Is_Reversed(Dir : Flex_Direction_Value) return Boolean;

   --  Size extraction from resolved style
   function Get_Main_Size(S : Size_2D; Dir : Flex_Direction_Value) return Pixel_Type;
   function Get_Cross_Size(S : Size_2D; Dir : Flex_Direction_Value) return Pixel_Type;
   function Make_Size(Main, Cross : Pixel_Type; Dir : Flex_Direction_Value) return Size_2D;

   function Main_Axis_Overflow
     (Style     : Resolved_Style;
      Direction : Flex_Direction_Value) return Overflow_Value;

   --  Automatic minimum size on one axis (CSS Flexbox 4.5). A declared
   --  minimum replaces it: Demand is then the answer. Otherwise it is
   --  Content_Min, or zero on an axis whose overflow is not visible,
   --  capped by Declared_Size. Pixel_Type'Last there means no cap.
   function Automatic_Minimum
     (Minimum_Declared : Boolean;
      Declared_Size    : Pixel_Type;
      Overflow         : Overflow_Value;
      Demand           : Pixel_Type;
      Content_Min      : Pixel_Type) return Pixel_Type;

   --  Automatic_Minimum with Minimum and Declared read from a style. A
   --  percentage Declared caps only when Container is known.
   function Axis_Minimum
     (Minimum     : Size_Value;
      Declared    : Size_Value;
      Overflow    : Overflow_Value;
      Demand      : Pixel_Type;
      Content_Min : Pixel_Type;
      Container   : Pixel_Type := 0.0) return Pixel_Type;

   --  What a flex item measured, every length in pixels.
   type Flex_Item_Sizes is record
      --  Flex base size.
      Base        : Pixel_Type := 0.0;
      --  Preferred size; a declared cross-axis percentage already
      --  resolved against the line.
      Preferred   : Size_2D := (0.0, 0.0);
      --  What min-width and min-height demand.
      Demand      : Size_2D := (0.0, 0.0);
      --  Min-content size.
      Content_Min : Size_2D := (0.0, 0.0);
      --  Declared width and height; Pixel_Type'Last where none applies.
      Declared    : Size_2D := (Pixel_Type'Last, Pixel_Type'Last);
      --  max-width and max-height; Pixel_Type'Last where none.
      Max         : Size_2D := (Pixel_Type'Last, Pixel_Type'Last);
      --  Whether the main one caps the automatic minimum: a percentage of
      --  a height the content may have given is none (CSS 2.1 10.7).
      Max_Caps    : Boolean := True;
      Margin      : Edge_Pixels := Zero_Edges;
      --  Its padding and border alone, which its hypothetical and flexed
      --  sizes hold whatever Max and its minimum say (CSS Flexbox 9.2,
      --  9.7).
      Least       : Size_2D := (0.0, 0.0);
   end record;

   --  A flex item's inputs from its own style and what it measured.
   function Make_Flex_Child_Info
     (Style     : Resolved_Style;
      Direction : Flex_Direction_Value;
      Sizes     : Flex_Item_Sizes) return Flex_Child_Info
     with Post =>
       Make_Flex_Child_Info'Result.Min_Main >= Get_Main_Size (Sizes.Least, Direction)
       and then Make_Flex_Child_Info'Result.Min_Cross
                  >= Get_Cross_Size (Sizes.Least, Direction);

   --  The container's flex settings over Container, its content box.
   function Make_Flex_Context
     (Style     : Resolved_Style;
      Container : Rectangle) return Flex_Layout_Context;

   -------------------------------------------------
   -- Grid Layout Types/Functions
   -------------------------------------------------

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  Rows and columns one grid item spans: a longer span is read as
   --  this.
   Max_Grid_Span : constant := 65_536;

   --  Track sizing on one axis (CSS Grid 12), lengths in pixels.

   --  A track's min and max track sizing functions. A percentage of no
   --  definite size is By_Auto (7.2.1).
   type Sizing_Min (Kind : Track_Min_Kind := By_Auto) is record
      case Kind is
         when By_Length                 => Length : Pixel_Type := 0.0;
         when By_Auto .. By_Max_Content => null;
      end case;
   end record;

   type Sizing_Max (Kind : Track_Size_Kind := By_Auto) is record
      case Kind is
         when By_Length                 => Length : Pixel_Type := 0.0;
         when By_Auto .. By_Max_Content => null;
         when By_Flex                   => Factor : Flex_Factor := 1.0;
      end case;
   end record;

   --  Fit is fit-content()'s limit, on a By_Auto minimum and a
   --  By_Max_Content maximum; Pixel_Type'Last for none.
   type Sizing_Track is record
      Min : Sizing_Min := (Kind => By_Auto);
      Max : Sizing_Max := (Kind => By_Auto);
      Fit : Pixel_Type := Pixel_Type'Last;
   end record;
   type Sizing_Track_Array is array (Positive range <>) of Sizing_Track;

   --  An item on tracks First to First + Span - 1 and its outer sizes
   --  there: the least it may be, its automatic minimum size where that
   --  is its content's (6.6), else Least, and its min-content and
   --  max-content contributions.
   type Track_Item is record
      First       : Positive   := 1;
      Span        : Positive   := 1;
      Least       : Pixel_Type := 0.0;
      Automatic   : Pixel_Type := 0.0;
      Min_Content : Pixel_Type := 0.0;
      Max_Content : Pixel_Type := 0.0;
   end record;
   type Track_Item_Array is array (Positive range <>) of Track_Item;

   --  The space the tracks and their gaps have. Without a definite one
   --  the container is as wide or tall as they come to, Least and Most
   --  its own min- and max- sizes. Only fr tracks stop at Most.
   type Space_Kind is (Definite, Min_Content_Constraint, Max_Content_Constraint);
   type Track_Space (Kind : Space_Kind := Max_Content_Constraint) is record
      case Kind is
         when Definite => Size : Pixel_Type := 0.0;
         when Min_Content_Constraint | Max_Content_Constraint =>
            Least : Pixel_Type := 0.0;
            Most  : Pixel_Type := Pixel_Type'Last;
      end case;
   end record;

   --  Each track's size. Stretch: tracks of a By_Auto maximum take the
   --  space left (12.8). Costs the tracks and what the items span, and a
   --  sort of the items and of an item's tracks.
   procedure Size_Tracks
     (Tracks  : Sizing_Track_Array;
      Items   : Track_Item_Array;
      Gap     : Pixel_Type;
      Space   : Track_Space;
      Stretch : Boolean;
      Sizes   : out Pixel_Array)
   with Pre => Sizes'First = Tracks'First and then Sizes'Last = Tracks'Last
     and then (for all I of Items =>
                 I.First >= Tracks'First and then I.Span <= Tracks'Last - I.First + 1);

   --  Sizes and the gaps between them. A collapsed track (7.2.3.2) is one
   --  of -Gap, here and in Size_Tracks: it takes up one gap beside it.
   function Tracks_Extent (Sizes : Pixel_Array; Gap : Pixel_Type) return Pixel_Type;

   --  The columns and rows as the widgets' solver takes them, until they
   --  move to Size_Tracks. Track_Auto is auto and max-content; the
   --  Track_Fit kinds are minmax(..., length), a track that grows from
   --  its minimum into free space up to the length.
   type Solver_Track_Kind is
     (Track_Auto, Track_Fr, Track_Px, Track_Pix, Track_Min_Content, Track_Em, Track_Rem,
      Track_Fit_Px, Track_Fit_Pix, Track_Fit_Em, Track_Fit_Rem);
   subtype Fit_Track_Kind is Solver_Track_Kind range Track_Fit_Px .. Track_Fit_Rem;

   type Solver_Min_Kind is
     (Min_Auto, Min_Px, Min_Pix, Min_Em, Min_Rem, Min_Min_Content, Min_Max_Content);
   subtype Length_Track_Min is Solver_Min_Kind range Min_Px .. Min_Rem;

   --  Value is fr units or the length as written, Min_Value the
   --  minimum's: neither is a pixel count (Definite_Track_Px).
   type Solver_Track is record
      Kind      : Solver_Track_Kind := Track_Fr;
      Value     : Float             := 1.0;
      Min_Kind  : Solver_Min_Kind   := Min_Auto;
      Min_Value : Float             := 0.0;
   end record;

   type Solver_Track_Array is array (Grid_Track_Index) of Solver_Track;

   --  Count 0: the columns share the width evenly.
   type Solver_Track_List is record
      Count  : Natural            := 0;
      Tracks : Solver_Track_Array := [others => <>];
   end record;

   type Solver_Template is record
      Columns, Rows : Natural := 0;
      Column_Tracks : Solver_Track_List;
      Column_Names  : Grid_Line_Names_Value := No_Line_Names;
      Row_Names     : Grid_Line_Names_Value := No_Line_Names;
   end record;

   --  Style's two templates for this solver. Columns naming a track it
   --  cannot size -- a percentage, a calc(), a viewport or dp length,
   --  0fr, fit-content() or an auto-repeat -- read as none. Rows are
   --  counted, whatever their sizes.
   function Template_Of (Style : Resolved_Style) return Solver_Template;

   type Grid_Layout_Context is record
      Container           : Rectangle;
      Columns             : Natural := 1;
      Explicit_Rows       : Natural := 0;  -- 0 => auto
      Row_Gap             : Pixel_Type := 0.0;
      Column_Gap          : Pixel_Type := 0.0;
      --  Whether tracks are floored at their items' preferred size, per
      --  axis. One flag for both let a horizontal overflow setting
      --  change row heights.
      Use_Preferred_Floor_X : Boolean := False;
      Use_Preferred_Floor_Y : Boolean := False;
      Column_Tracks       : Solver_Track_List;
      --  The container's grid-template-areas, which items name.
      Areas               : Adi.Grid_Areas.Area_Map := Adi.Grid_Areas.No_Areas;
      --  The names its column and row track lists give their lines.
      Column_Names        : Adi.Grid_Lines.Line_Names := Adi.Grid_Lines.No_Names;
      Row_Names           : Adi.Grid_Lines.Line_Names := Adi.Grid_Lines.No_Names;
      --  The container's `direction`: in rtl column 1 is at the right
      --  and the tracks run leftwards from the container's right edge.
      Inline_Direction    : Direction_Value := Dir_LTR;
   end record;

   type Grid_Child_Info is record
      -- Input properties
      Active           : Boolean := True;
      Grid_Column      : Natural := 0; -- 0 => auto
      Grid_Row         : Natural := 0; -- 0 => auto
      Grid_Column_Span : Natural := 1;
      Grid_Row_Span    : Natural := 1;
      Min_Width        : Pixel_Type := 0.0;
      Min_Height       : Pixel_Type := 0.0;
      Pref_Width       : Pixel_Type := 0.0;
      Pref_Height      : Pixel_Type := 0.0;

      -- Output (computed by layout)
      Computed_X       : Pixel_Type := 0.0;
      Computed_Y       : Pixel_Type := 0.0;
      Computed_Width   : Pixel_Type := 0.0;
      Computed_Height  : Pixel_Type := 0.0;
   end record;

   type Grid_Child_Info_Array is array (Positive range <>) of Grid_Child_Info;

   procedure Compute_Grid_Layout(
      Context  : Grid_Layout_Context;
      Children : in out Grid_Child_Info_Array);

   --  Also reports the width each column came to.
   procedure Compute_Grid_Layout
     (Context  : Grid_Layout_Context;
      Children : in out Grid_Child_Info_Array;
      Columns  : out Pixel_Array)
   with Pre => Columns'Length = Natural'Max (1, Context.Columns);

   function Grid_To_Rectangles(
      Children : Grid_Child_Info_Array) return Rectangle_Array;

   --  The container's grid settings over Container, its content box. Its
   --  explicit grid is its template's columns and rows, or its areas',
   --  whichever are more, at least one column; columns its areas add past
   --  its track list are auto.
   function Make_Grid_Context
     (Style     : Resolved_Style;
      Container : Rectangle) return Grid_Layout_Context;

   --  The same for a container whose tracks Size_Tracks sizes: the
   --  template as written, whatever its tracks, and no Column_Tracks;
   --  no columns where neither template nor areas have any. An auto-repeat
   --  is repeated as many times as given.
   function Make_Explicit_Grid
     (Style : Resolved_Style; Column_Repeats, Row_Repeats : Positive := 1)
      return Grid_Layout_Context;

   --  How many tracks List names, its auto-repeat repeated Repeats times.
   function Track_Count (List : Grid_Track_List; Repeats : Positive) return Natural is
     (List.Count
      + (if List.Repeat.Kind = No_Auto_Repeat then 0
         else (Repeats - 1) * (List.Repeat.Last - List.Repeat.First + 1)));

   --  An active grid item placed by its own style's numeric fields.
   function Make_Grid_Child_Info
     (Style     : Resolved_Style;
      Preferred : Size_2D;
      Minimum   : Size_2D) return Grid_Child_Info;

   --  The same, placed by its lines in Context's grid (Place_Item).
   function Make_Grid_Child_Info
     (Context   : Grid_Layout_Context;
      Style     : Resolved_Style;
      Preferred : Size_2D;
      Minimum   : Size_2D) return Grid_Child_Info;

   --  A container's grid-template-areas.
   function Areas_Of (Style : Resolved_Style) return Adi.Grid_Areas.Area_Map;

   --  A line that is auto.
   Auto_Line : constant Integer := Integer'First;

   --  An item's first column and row, or Auto_Line, and the columns and
   --  rows it spans, in Context's grid (CSS Grid 8.3, 8.3.1). Each of
   --  its four lines is the one its style names (Grid_Lines), or where
   --  none is named, its numeric field's: Grid_Column or Grid_Row as a
   --  line, the span fields as a span. A name is looked up among the
   --  template's line names and the -start and -end lines each area
   --  gives; lines outside the explicit grid all carry every name, those
   --  before its first being less than 1.
   procedure Place_Lines
     (Context                : Grid_Layout_Context;
      Item                   : Resolved_Style;
      Column, Row            : out Integer;
      Column_Span, Row_Span  : out Positive);

   --  The same, 0 for auto, in a widget's grid, which makes no track
   --  before the first and no column past the last: a line before the
   --  grid is read as its first, and Grid_Placement holds a column
   --  within the grid.
   procedure Place_Item
     (Context                : Grid_Layout_Context;
      Item                   : Resolved_Style;
      Column, Row            : out Natural;
      Column_Span, Row_Span  : out Natural);

   --  A definite track's width, in pixels, and whether it is one.
   function Is_Definite_Track (Spec : Solver_Track) return Boolean;
   function Definite_Track_Px (Spec : Solver_Track) return Pixel_Type;

   --  The most a Track_Fit track grows to, in pixels.
   function Fit_Track_Limit_Px (Spec : Solver_Track) return Pixel_Type
     with Pre => Spec.Kind in Fit_Track_Kind;

   --  A track's minimum length, in pixels: its base size.
   function Track_Min_Px (Spec : Solver_Track) return Pixel_Type
     with Pre => Spec.Min_Kind in Length_Track_Min;
end Adi.Layout_Util;
