pragma Ada_2022;

with Ada.Directories;
with Ada.Environment_Variables;
with Adi.Core;           use Adi.Core;
with Adi.CSS_Styles;     use Adi.CSS_Styles;
with Adi.SDL;            use Adi.SDL;
with Adi.SDL.TTF;
with Adi.Widget;         use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget_Styles;  use Adi.Widget_Styles;
with Adi.Window;
with Test_Mouse_Probe;
with Test_Support;       use Test_Support;

--  A box scrolling across: its block lines span what its content needs,
--  how far that content reaches is its scroll extent, and an offset
--  within it moves what is drawn and where a point lands.

procedure Horizontal_Scroll_Test is

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Label.Label_Handle;

   Eps : constant Pixel_Type := 0.01;

   Viewport : constant Pixel_Type := 200.0;

   Long_Text : constant String :=
     "The quick brown fox jumps over the lazy dog and keeps on running";

   procedure Assert_Close
     (Actual, Expected : Pixel_Type; Message : String) is
   begin
      Assert (abs (Actual - Expected) <= Eps,
              Message & " (got" & Actual'Image
              & ", expected" & Expected'Image & ")");
   end Assert_Close;

   Across : constant Widget_Style :=
     Style_Of .Overflow_X (Overflow_Auto) .Build;
   Nowrap : constant Widget_Style :=
     Style_Of .Text_Wrap_Mode (TWM_Nowrap) .Build;
   Wraps : constant Widget_Style :=
     Style_Of .Text_Wrap_Mode (TWM_Wrap) .Build;
   Short : constant Widget_Style :=
     Style_Of .Height (Size (Px (10.0))) .Build;

   function Sized (W : Float) return Widget_Style is
     (Style_Of .Width (Size (Px (W))) .Height (Size (Px (10.0))) .Build);

   function New_Box (Style : Widget_Style) return Widget_Handle is
      B : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
   begin
      Set_Part_Style (B, Main_Part, Style);
      return B;
   end New_Box;

   function New_Label (Text : String; Style : Widget_Style)
     return Widget_Handle
   is
      L : constant Widget_Handle := +Adi.Widget.Label.Create_Handle (Text);
   begin
      Set_Part_Style (L, Main_Part, Style);
      return L;
   end New_Label;

   procedure Lay_Out (Box : Widget_Handle) is
   begin
      Set_Geometry (Box, (0.0, 0.0, Viewport, 300.0));
      Layout_Tree (Box);
   end Lay_Out;

   ---------------------------------------------------------------------------
   --  Content wider than the viewport is laid out at its width.
   ---------------------------------------------------------------------------

   procedure Test_Declared_Width is
      S     : Widget_Handle := New_Box (Across);
      Child : constant Widget_Handle := New_Box (Sized (800.0));
   begin
      Section ("a declared width wider than the viewport");
      Add_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Child).Width, 800.0,
                    "the child keeps its width");
      Assert_Close (Get_Scroll_Content_Width (S), 800.0,
                    "and the box reaches as far");
      Destroy (S);
   end Test_Declared_Width;

   procedure Test_Nowrap_Widens_The_Line is
      S       : Widget_Handle := New_Box (Across);
      Text    : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Sibling : constant Widget_Handle := New_Box (Short);
      Need    : Pixel_Type;
   begin
      Section ("text that does not wrap widens the line");
      Add_Child (S, Text);
      Add_Child (S, Sibling);
      Lay_Out (S);
      Need := Effective_Min_Size (Text).Width;
      Assert (Need > Viewport,
              "the text is wider than the viewport, it needs" & Need'Image);
      Assert_Close (Get_Geometry (Text).Width, Need,
                    "the label is laid out at the text's width");
      Assert_Close (Get_Geometry (Sibling).Width, Need,
                    "a child of auto width spans the same line");
      Assert_Close (Get_Scroll_Content_Width (S), Need,
                    "the box reaches the line's end");
      Destroy (S);
   end Test_Nowrap_Widens_The_Line;

   procedure Test_Wrapping_Text_Wraps_At_The_Viewport is
      S    : Widget_Handle := New_Box (Across);
      Text : constant Widget_Handle := New_Label (Long_Text, Wraps);
      Line : constant Widget_Handle := New_Label ("x", Wraps);
   begin
      Section ("text that wraps wraps at the viewport");
      Add_Child (S, Text);
      Add_Child (S, Line);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Text).Width, Viewport,
                    "the line is the viewport: a minimum, not a preference");
      Assert (Get_Geometry (Text).Height > 1.5 * Get_Geometry (Line).Height,
              "so the text breaks into lines");
      Assert_Close (Get_Scroll_Content_Width (S), Viewport,
                    "and there is nothing to scroll across");
      Destroy (S);
   end Test_Wrapping_Text_Wraps_At_The_Viewport;

   procedure Test_Visible_Overflow_Is_Unchanged is
      S    : Widget_Handle := New_Box (Style_Of.Build);
      Text : constant Widget_Handle := New_Label (Long_Text, Nowrap);
   begin
      Section ("a box that does not scroll across keeps its line");
      Add_Child (S, Text);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Text).Width, Viewport,
                    "the label gets the content box, its text overflows it");
      Assert_Close (Get_Scroll_Content_Width (S), Viewport,
                    "and the box reports its content box");
      Destroy (S);
   end Test_Visible_Overflow_Is_Unchanged;

   procedure Test_Nested_Clip_Widens_Nothing is
      S     : Widget_Handle := New_Box (Across);
      Inner : constant Widget_Handle :=
        New_Box (Style_Of .Overflow_X (Overflow_Hidden) .Build);
      Text  : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Deep  : constant Widget_Handle := New_Box (Sized (600.0));
   begin
      Section ("a child that clips across widens nothing");
      Add_Child (Inner, Text);
      Add_Child (Inner, Deep);
      Add_Child (S, Inner);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Inner).Width, Viewport,
                    "the clipping child gets the viewport");
      Assert_Close (Get_Scroll_Content_Width (S), Viewport,
                    "what it clips adds nothing to the extent");
      Destroy (S);
   end Test_Nested_Clip_Widens_Nothing;

   procedure Test_Deeper_Boxes_Reach_The_Extent is
      S     : Widget_Handle := New_Box (Across);
      Inner : constant Widget_Handle := New_Box (Style_Of.Build);
      Deep  : constant Widget_Handle := New_Box (Sized (600.0));
   begin
      Section ("a descendant's box reaches the extent");
      Add_Child (Inner, Deep);
      Add_Child (S, Inner);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Inner).Width, Viewport,
                    "a declared width further down does not widen the line");
      Assert_Close (Get_Scroll_Content_Width (S), 600.0,
                    "but the box it overflows does not bound the extent");
      Destroy (S);
   end Test_Deeper_Boxes_Reach_The_Extent;

   procedure Test_Percentage_Of_The_Viewport is
      S    : Widget_Handle := New_Box (Across);
      Text : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Half : constant Widget_Handle :=
        New_Box (Style_Of .Width (Size (Pct (50.0)))
                          .Height (Size (Px (10.0))) .Build);
   begin
      Section ("a percentage resolves against the viewport");
      Add_Child (S, Text);
      Add_Child (S, Half);
      Lay_Out (S);
      Assert (Get_Scroll_Content_Width (S) > Viewport,
              "the line is wider than the viewport");
      Assert_Close (Get_Geometry (Half).Width, Viewport / 2.0,
                    "width: 50% is half the containing block, the viewport");
      Destroy (S);
   end Test_Percentage_Of_The_Viewport;

   --  The line comes from content minimums, which read no geometry, so
   --  laying out again does not move it: no ratchet pass over pass.
   procedure Test_Line_Is_Stable is
      Parent : Widget_Handle :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Row) .Build);
      S      : constant Widget_Handle :=
        New_Box (Style_Of .Overflow_X (Overflow_Auto)
                          .Flex_Grow (1.0) .Build);
      Text   : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Half   : constant Widget_Handle :=
        New_Box (Style_Of .Width (Size (Pct (80.0)))
                          .Height (Size (Px (10.0))) .Build);
      Row_Box : constant Widget_Handle :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Row) .Build);
      Wrapping : constant Widget_Handle := New_Label (Long_Text, Wraps);
      --  A percentage minimum past 100% of a box the line sizes.
      Inner  : constant Widget_Handle := New_Box (Style_Of.Build);
      Deep   : constant Widget_Handle :=
        New_Box (Style_Of .Min_Width (Size (Pct (150.0)))
                          .Height (Size (Px (10.0))) .Build);
      Firsts : array (1 .. 5) of Pixel_Type;
   begin
      Section ("the line is the same pass after pass");
      Add_Child (Inner, Deep);
      Add_Child (S, Inner);
      Add_Child (Row_Box, New_Label ("one two three", Nowrap));
      Add_Child (Row_Box, New_Label ("four five six", Nowrap));
      Add_Child (S, Text);
      Add_Child (S, Half);
      Add_Child (S, Row_Box);
      Add_Child (S, Wrapping);
      Add_Child (Parent, S);
      for Pass in 1 .. 6 loop
         Set_Geometry (Parent, (0.0, 0.0, Viewport, 300.0));
         Layout_Tree (Parent);
         if Pass = 1 then
            Firsts := [Get_Scroll_Content_Width (S),
                       Get_Geometry (Text).Width,
                       Get_Geometry (Half).Width,
                       Get_Geometry (Wrapping).Height,
                       Get_Geometry (Deep).Width];
         else
            Assert_Close (Get_Scroll_Content_Width (S), Firsts (1),
                          "pass" & Pass'Image & ": the extent holds");
            Assert_Close (Get_Geometry (Text).Width, Firsts (2),
                          "pass" & Pass'Image & ": the text's width holds");
            Assert_Close (Get_Geometry (Half).Width, Firsts (3),
                          "pass" & Pass'Image & ": the percentage holds");
            Assert_Close (Get_Geometry (Wrapping).Height, Firsts (4),
                          "pass" & Pass'Image & ": the wrapped height holds");
            Assert_Close (Get_Geometry (Deep).Width, Firsts (5),
                          "pass" & Pass'Image
                          & ": a percentage minimum holds");
         end if;
      end loop;
      Assert (Firsts (1) > Get_Geometry (S).Width,
              "and the box has something to scroll across");
      Assert_Close (Firsts (5), 1.5 * Get_Geometry (Inner).Width,
                    "the minimum resolves against its containing block");
      Destroy (Parent);
   end Test_Line_Is_Stable;

   --  Measurement stacks the children at the width layout gives them.
   procedure Test_Measured_At_The_Line is
      Parent : Widget_Handle :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Column) .Build);
      S      : constant Widget_Handle := New_Box (Across);
      Text   : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Wrapping : constant Widget_Handle := New_Label (Long_Text, Wraps);
   begin
      Section ("a box is measured at its line");
      Add_Child (S, Text);
      Add_Child (S, Wrapping);
      Add_Child (Parent, S);
      Set_Geometry (Parent, (0.0, 0.0, Viewport, 600.0));
      Layout_Tree (Parent);
      Assert_Close
        (Get_Geometry (S).Height,
         Get_Geometry (Text).Height + Get_Geometry (Wrapping).Height,
         "its height is its children's, as laid out on the wider line");
      Assert_Close (Get_Geometry (Wrapping).Width, Get_Geometry (Text).Width,
                    "the wrapping text wraps at the line it is given");
      Destroy (Parent);
   end Test_Measured_At_The_Line;

   ---------------------------------------------------------------------------
   --  Right to left the line runs past the left edge.
   ---------------------------------------------------------------------------

   procedure Test_RTL_Line is
      S    : Widget_Handle :=
        New_Box (Style_Of .Overflow_X (Overflow_Auto)
                          .Direction (Dir_RTL) .Build);
      Text : constant Widget_Handle := New_Label (Long_Text, Nowrap);
      Need : Pixel_Type;
   begin
      Section ("right to left, the line runs past the left edge");
      Add_Child (S, Text);
      Lay_Out (S);
      Need := Get_Geometry (Text).Width;
      Assert (Need > Viewport, "the line is wider than the viewport");
      Assert_Close (Get_Geometry (Text).X + Need, Viewport,
                    "it ends at the content box's right edge");
      Assert_Close (Get_Scroll_Content_Width (S), Need,
                    "and the box reaches its start on the left");
      Destroy (S);
   end Test_RTL_Line;

   --  CSS 2.1 10.3.3: over-constrained, the end margin gives way, which
   --  right to left is the left one.
   procedure Test_RTL_Declared_Width_Sits_Right is
      S     : Widget_Handle :=
        New_Box (Style_Of .Direction (Dir_RTL) .Build);
      Child : constant Widget_Handle := New_Box (Sized (50.0));
   begin
      Section ("right to left, a narrower child sits right");
      Add_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Child).X, Viewport - 50.0,
                    "the child ends at the right edge");
      Destroy (S);
   end Test_RTL_Declared_Width_Sits_Right;

   --  Extents taken from children go with them, on both axes.
   procedure Test_Extents_Leave_With_Children is
      S     : Widget_Handle :=
        New_Box (Style_Of .Overflow_X (Overflow_Auto)
                          .Overflow_Y (Overflow_Auto) .Build);
      Child : Widget_Handle :=
        New_Box (Style_Of .Width (Size (Px (800.0)))
                          .Height (Size (Px (800.0)))
                          .Min_Height (Size (Px (800.0))) .Build);
   begin
      Section ("extents leave with the children");
      Add_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Scroll_Content_Width (S), 800.0, "the child reaches 800 across");
      Assert (Get_Scroll_Content_Height (S) >= 800.0, "and 800 down");
      Set_Scroll_Offset_Y (S, 400.0);
      Assert_Close (Get_Scroll_Offset_Y (S), 400.0, "the box scrolls down");

      Remove_Child (S, Child);
      Destroy (Child);
      Lay_Out (S);
      Assert_Close (Get_Scroll_Content_Width (S), Viewport,
                    "without it the box reaches its content box across");
      Assert_Close (Get_Scroll_Max_Offset_Y (S), 0.0,
                    "and has nothing to scroll down");
      Assert_Close (Get_Scroll_Offset_Y (S), 0.0, "so its offset is gone");
      Destroy (S);
   end Test_Extents_Leave_With_Children;

   ---------------------------------------------------------------------------
   --  The offset.
   ---------------------------------------------------------------------------

   procedure Test_Offset_Clamps is
      S     : Widget_Handle := New_Box (Across);
      Child : Widget_Handle := New_Box (Sized (800.0));
   begin
      Section ("the offset stays within what can be shown");
      Add_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Scroll_Max_Offset_X (S), 600.0,
                    "left to right it runs to the content past the viewport");
      Assert_Close (Get_Scroll_Min_Offset_X (S), 0.0, "from zero");
      Set_Scroll_Offset_X (S, 1_000.0);
      Assert_Close (Get_Scroll_Offset_X (S), 600.0, "past the end it stops");
      Set_Scroll_Offset_X (S, -50.0);
      Assert_Close (Get_Scroll_Offset_X (S), 0.0,
                    "and before the start, which cannot be scrolled to");

      Set_Scroll_Offset_X (S, 450.0);
      Set_Geometry (S, (0.0, 0.0, 500.0, 300.0));
      Layout_Tree (S);
      Assert_Close (Get_Scroll_Offset_X (S), 300.0,
                    "a box that grows keeps no more than it can show");
      Set_Geometry (S, (0.0, 0.0, 1_000.0, 300.0));
      Layout_Tree (S);
      Assert_Close (Get_Scroll_Offset_X (S), 0.0,
                    "and none once everything fits");

      Lay_Out (S);
      Set_Scroll_Offset_X (S, 100.0);
      Set_Part_Style (S, Main_Part,
                      Style_Of .Overflow_X (Overflow_Hidden) .Build);
      Layout_Tree (S);
      Assert_Close (Get_Scroll_Max_Offset_X (S), 0.0,
                    "a box that stops scrolling across has no range");
      Assert_Close (Get_Scroll_Offset_X (S), 0.0, "and gives its offset up");

      Set_Part_Style (S, Main_Part, Across);
      Lay_Out (S);
      Set_Scroll_Offset_X (S, 500.0);
      Assert_Close (Get_Scroll_Offset_X (S), 500.0, "scrolled across again");
      Remove_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Scroll_Max_Offset_X (S), 0.0,
                    "a box whose child is gone has nothing to scroll across");
      Assert_Close (Get_Scroll_Offset_X (S), 0.0, "and gives its offset up");
      Destroy (Child);
      Destroy (S);
   end Test_Offset_Clamps;

   procedure Test_Wheel_Across is
      S     : Widget_Handle := New_Box (Across);
      Child : constant Widget_Handle := New_Box (Sized (800.0));
      Down  : Widget_Handle :=
        New_Box (Style_Of .Overflow_Y (Overflow_Auto) .Build);
      Wide  : constant Widget_Handle := New_Box (Sized (800.0));
   begin
      Section ("a wheel across");
      Add_Child (S, Child);
      Lay_Out (S);
      declare
         R : constant Widget_Ref := Borrow (S);
      begin
         Handle_Scroll_Mouse_Wheel (R.Ptr.all, 1.0, 0.0);
      end;
      Assert (Get_Scroll_Offset_X (S) > 0.0,
              "a notch right scrolls right, by"
              & Get_Scroll_Offset_X (S)'Image);
      Assert_Close (Get_Scroll_Offset_Y (S), 0.0, "and not down");
      declare
         R : constant Widget_Ref := Borrow (S);
      begin
         Handle_Scroll_Mouse_Wheel (R.Ptr.all, -1.0, 0.0);
      end;
      Assert_Close (Get_Scroll_Offset_X (S), 0.0, "a notch left comes back");

      Add_Child (Down, Wide);
      Lay_Out (Down);
      declare
         R : constant Widget_Ref := Borrow (Down);
      begin
         Handle_Scroll_Mouse_Wheel (R.Ptr.all, 1.0, 0.0);
      end;
      Assert_Close (Get_Scroll_Offset_X (Down), 0.0,
                    "a box scrolling only down does not move across");
      Destroy (S);
      Destroy (Down);
   end Test_Wheel_Across;

   procedure Test_Shifted_Wheel is
      procedure Check (Shift : Boolean; DX, DY, Want_X, Want_Y : Pixel_Type;
                       Message : String)
      is
         X : Pixel_Type := DX;
         Y : Pixel_Type := DY;
      begin
         Adi.Window.Map_Shifted_Wheel (Shift, X, Y);
         Assert (X = Want_X and then Y = Want_Y,
                 Message & " (got" & X'Image & Y'Image & ")");
      end Check;
   begin
      Section ("Shift turns a vertical wheel across");
      Check (True, 0.0, -1.0, 1.0, 0.0, "a notch down with Shift is right");
      Check (True, 0.0, 2.0, -2.0, 0.0, "two up with Shift are two left");
      Check (False, 0.0, -1.0, 0.0, -1.0, "without Shift it stays down");
      Check (True, 0.5, -1.0, 0.5, -1.0,
             "a wheel already across is left alone");
   end Test_Shifted_Wheel;

   ---------------------------------------------------------------------------
   --  Right to left the offset is negative and starts at zero.
   ---------------------------------------------------------------------------

   procedure Test_RTL_Start is
      S     : Widget_Handle :=
        New_Box (Style_Of .Overflow_X (Overflow_Auto)
                          .Direction (Dir_RTL) .Build);
      Child : constant Widget_Handle := New_Box (Sized (800.0));
   begin
      Section ("right to left, the start is zero and the end negative");
      Add_Child (S, Child);
      Lay_Out (S);
      Assert_Close (Get_Geometry (Child).X, Viewport - 800.0,
                    "the content runs past the left edge");
      Assert_Close (Get_Scroll_Offset_X (S), 0.0,
                    "the box starts at the inline start, its right edge");
      Assert_Close (Get_Scroll_Min_Offset_X (S), -600.0,
                    "it scrolls left as far as the content reaches");
      Assert_Close (Get_Scroll_Max_Offset_X (S), 0.0, "and not right of it");
      Set_Scroll_Offset_X (S, 100.0);
      Assert_Close (Get_Scroll_Offset_X (S), 0.0,
                    "right of the start is out of reach");
      declare
         R : constant Widget_Ref := Borrow (S);
      begin
         Handle_Scroll_Mouse_Wheel (R.Ptr.all, -1.0, 0.0);
      end;
      Assert (Get_Scroll_Offset_X (S) < 0.0, "a notch left scrolls left");
      Set_Scroll_Offset_X (S, -1_000.0);
      Assert_Close (Get_Scroll_Offset_X (S), -600.0, "up to the end");
      Destroy (S);
   end Test_RTL_Start;

   ---------------------------------------------------------------------------
   --  Through a window: hit testing and the wheel's targets.
   ---------------------------------------------------------------------------

   --  A page scrolling down holds a strip scrolling across, which holds
   --  a row with a probe at each end and room between them.
   type Scene is record
      Win       : Adi.Window.Window_Handle;
      Page      : Widget_Handle;
      Strip     : Widget_Handle;
      First     : Widget_Handle;
      Last      : Widget_Handle;
   end record;

   Probe_Style : constant Widget_Style :=
     Style_Of .Width (Size (Px (100.0))) .Height (Size (Px (60.0)))
              .Flex_Shrink (0.0) .Build;

   function Open_Scene (Strip_Style : Widget_Style) return Scene is
      Result : Scene;
      Root   : constant Widget_Handle :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Column) .Build);
      Ends   : constant Widget_Handle :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Row)
                          .Width (Size (Px (1_000.0)))
                          .Height (Size (Px (60.0))) .Build);
      Gap    : constant Widget_Handle :=
        New_Box (Style_Of .Width (Size (Px (800.0))) .Flex_Shrink (0.0)
                          .Build);
      Tall   : constant Widget_Handle :=
        New_Box (Style_Of .Height (Size (Px (600.0)))
                          .Min_Height (Size (Px (600.0))) .Build);
   begin
      Result.Page :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Column)
                          .Overflow_Y (Overflow_Auto)
                          .Height (Size (Px (200.0)))
                          .Min_Height (Size (Px (200.0))) .Build);
      Result.Strip := New_Box (Strip_Style);
      Result.First := Test_Mouse_Probe.Create_Handle;
      Result.Last  := Test_Mouse_Probe.Create_Handle;
      Set_Part_Style (Result.First, Main_Part, Probe_Style);
      Set_Part_Style (Result.Last, Main_Part, Probe_Style);
      Add_Child (Ends, Result.First);
      Add_Child (Ends, Gap);
      Add_Child (Ends, Result.Last);
      Add_Child (Result.Strip, Ends);
      Add_Child (Result.Page, Result.Strip);
      Add_Child (Result.Page, Tall);
      Add_Child (Root, Result.Page);
      Result.Win := Adi.Window.Create_Window_Handle ("Across", (300.0, 300.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (Result.Win, False);
      Adi.Window.Set_Root (Result.Win, Root);
      Adi.Window.Render (Result.Win);
      return Result;
   end Open_Scene;

   Strip_Across : constant Widget_Style :=
     Style_Of .Overflow_X (Overflow_Auto)
              .Height (Size (Px (80.0))) .Min_Height (Size (Px (80.0)))
              .Build;

   procedure Click (Win : Adi.Window.Window_Handle; X, Y : Pixel_Type) is
   begin
      Adi.Window.On_Mouse_Down (Win, X, Y, Left_Button, 1);
      Adi.Window.On_Mouse_Up (Win, X, Y, Left_Button);
   end Click;

   procedure Test_Hit_At_An_Offset is
      Sc     : Scene := Open_Scene (Strip_Across);
      Offset : Pixel_Type;
   begin
      Section ("a point is mapped through the offset");
      Set_Scroll_Offset_X (Sc.Strip, 1_000.0);
      Adi.Window.Render (Sc.Win);
      Offset := Get_Scroll_Offset_X (Sc.Strip);
      Assert_Close (Offset, Get_Scroll_Max_Offset_X (Sc.Strip),
                    "the strip scrolled to its end");
      Assert (Offset > 600.0, "far enough that the last probe is in view");

      Assert_Close
        (Adi.Window.Geometry_In_Window (Sc.Last).X,
         Get_Geometry (Sc.Last).X - Offset,
         "the last probe is drawn left of where it was laid out");

      Click (Sc.Win, 250.0, 30.0);
      Assert (Test_Mouse_Probe.Down_Count (Sc.Last) = 1
                and then Test_Mouse_Probe.Down_Count (Sc.First) = 0,
              "a click where it is drawn reaches the last probe");
      Assert_Close (Test_Mouse_Probe.Last_Down (Sc.Last).X, 250.0 + Offset,
                    "at the point in its own layout space");

      Set_Scroll_Offset_X (Sc.Strip, 0.0);
      Adi.Window.Render (Sc.Win);
      Click (Sc.Win, 50.0, 30.0);
      Assert (Test_Mouse_Probe.Down_Count (Sc.First) = 1,
              "back at the start the first probe answers");
      Adi.Window.Destroy (Sc.Win);
   end Test_Hit_At_An_Offset;

   procedure Test_RTL_Hit is
      Sc : Scene :=
        Open_Scene (Style_Of .Overflow_X (Overflow_Auto)
                             .Direction (Dir_RTL)
                             .Height (Size (Px (80.0)))
                             .Min_Height (Size (Px (80.0))) .Build);
      Offset : Pixel_Type;
   begin
      Section ("right to left, a point is mapped through a negative offset");
      Click (Sc.Win, 250.0, 30.0);
      Assert (Test_Mouse_Probe.Down_Count (Sc.First) = 1,
              "unscrolled, the row's start is at the right");
      Set_Scroll_Offset_X (Sc.Strip, -1_000.0);
      Adi.Window.Render (Sc.Win);
      Offset := Get_Scroll_Offset_X (Sc.Strip);
      Assert (Offset < -600.0, "the strip scrolled left to its end");
      Click (Sc.Win, 50.0, 30.0);
      Assert (Test_Mouse_Probe.Down_Count (Sc.Last) = 1,
              "where the row ends, on the left, the last probe answers");
      Assert_Close (Test_Mouse_Probe.Last_Down (Sc.Last).X, 50.0 + Offset,
                    "at the point in its own layout space");
      Adi.Window.Destroy (Sc.Win);
   end Test_RTL_Hit;

   --  Each axis goes to the nearest widget under the pointer scrolling
   --  on it: the strip takes a wheel across, the page one down.
   procedure Test_Wheel_Targets is
      Sc : Scene := Open_Scene (Strip_Across);
   begin
      Section ("each axis goes to the nearest widget scrolling on it");
      Adi.Window.On_Mouse_Wheel (Sc.Win, 150.0, 30.0, 0.0, -1.0);
      Assert (Get_Scroll_Offset_Y (Sc.Page) > 0.0,
              "a notch down over the strip scrolls the page");
      Assert_Close (Get_Scroll_Offset_X (Sc.Strip), 0.0,
                    "and does not move the strip");
      Adi.Window.Render (Sc.Win);
      declare
         Page_Y : constant Pixel_Type := Get_Scroll_Offset_Y (Sc.Page);
         --  Low in the strip, the part the page left in view.
         Y      : constant Pixel_Type := 70.0;
         Step   : Pixel_Type;
      begin
         --  The strip moved up with the page; aim where it is now.
         Assert (Adi.Window.Geometry_In_Window (Sc.Strip).Y + Y > 0.0,
                 "that part of the strip is still in view");
         Adi.Window.On_Mouse_Wheel
           (Sc.Win, 150.0,
            Adi.Window.Geometry_In_Window (Sc.Strip).Y + Y, 1.0, 0.0);
         Assert (Get_Scroll_Offset_X (Sc.Strip) > 0.0,
                 "a notch right over it scrolls the strip");
         Assert_Close (Get_Scroll_Offset_Y (Sc.Page), Page_Y,
                       "and leaves the page where it was");
         Step := Get_Scroll_Offset_X (Sc.Strip);
         Adi.Window.On_Mouse_Wheel
           (Sc.Win, 150.0,
            Adi.Window.Geometry_In_Window (Sc.Strip).Y + Y, 1.0, -1.0);
         Assert (Get_Scroll_Offset_Y (Sc.Page) > Page_Y,
                 "a diagonal one moves the page down");
         Assert (Get_Scroll_Offset_X (Sc.Strip) > Step,
                 "and the strip across, both at once");
      end;
      Adi.Window.Destroy (Sc.Win);
   end Test_Wheel_Targets;

   --  A strip scrolling across inside another: the inner one takes the
   --  wheel; one scrolling only down passes it to the outer.
   procedure Test_Nested_Across is
      Sc : Scene :=
        Open_Scene (Style_Of .Overflow_X (Overflow_Auto)
                             .Overflow_Y (Overflow_Auto)
                             .Height (Size (Px (80.0)))
                             .Min_Height (Size (Px (80.0))) .Build);
   begin
      Section ("nested, the inner one first");
      Set_Part_Style
        (Sc.Page, Main_Part,
         Style_Of .Display (Flex) .Flex_Direction (Column)
                  .Overflow_X (Overflow_Auto) .Overflow_Y (Overflow_Auto)
                  .Height (Size (Px (200.0)))
                  .Min_Height (Size (Px (200.0))) .Build);
      Add_Child (Sc.Page, New_Box (Sized (900.0)));
      Adi.Window.Render (Sc.Win);
      Assert (Get_Scroll_Max_Offset_X (Sc.Page) > 0.0
                and then Get_Scroll_Max_Offset_X (Sc.Strip) > 0.0,
              "both scroll across");
      Adi.Window.On_Mouse_Wheel (Sc.Win, 150.0, 30.0, 1.0, 0.0);
      Assert (Get_Scroll_Offset_X (Sc.Strip) > 0.0
                and then Get_Scroll_Offset_X (Sc.Page) = 0.0,
              "the inner one takes a notch across");

      Set_Part_Style
        (Sc.Strip, Main_Part,
         Style_Of .Overflow_Y (Overflow_Auto)
                  .Height (Size (Px (80.0)))
                  .Min_Height (Size (Px (80.0))) .Build);
      Adi.Window.Render (Sc.Win);
      Adi.Window.On_Mouse_Wheel (Sc.Win, 150.0, 30.0, 1.0, 0.0);
      Assert (Get_Scroll_Offset_X (Sc.Page) > 0.0,
              "one scrolling only down passes it to the outer");
      Adi.Window.Destroy (Sc.Win);
   end Test_Nested_Across;

   procedure Init_Fonts is
      Font : constant String := "vendor/open-sans/static/OpenSans-Regular.ttf";
      Ok   : Adi.SDL.C_bool;
   begin
      if not Ada.Environment_Variables.Exists ("ADI_FALLBACK_FONT")
        and then Ada.Directories.Exists (Font)
      then
         Ada.Environment_Variables.Set ("ADI_FALLBACK_FONT", Font);
      end if;
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ok := SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS);
      Assert (Boolean (Ok), "SDL_Init succeeds");
      Ok := Adi.SDL.TTF.TTF_Init;
      Assert (Boolean (Ok), "TTF_Init succeeds");
   end Init_Fonts;

begin
   Start_Suite ("Horizontal Scroll Test");
   Init_Fonts;

   Test_Declared_Width;
   Test_Nowrap_Widens_The_Line;
   Test_Wrapping_Text_Wraps_At_The_Viewport;
   Test_Visible_Overflow_Is_Unchanged;
   Test_Nested_Clip_Widens_Nothing;
   Test_Deeper_Boxes_Reach_The_Extent;
   Test_Percentage_Of_The_Viewport;
   Test_Line_Is_Stable;
   Test_Measured_At_The_Line;
   Test_RTL_Line;
   Test_RTL_Declared_Width_Sits_Right;
   Test_Extents_Leave_With_Children;
   Test_Offset_Clamps;
   Test_Wheel_Across;
   Test_Shifted_Wheel;
   Test_RTL_Start;
   Test_Hit_At_An_Offset;
   Test_RTL_Hit;
   Test_Wheel_Targets;
   Test_Nested_Across;

   Finish;
end Horizontal_Scroll_Test;
