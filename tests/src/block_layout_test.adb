pragma Ada_2022;

with Adi.Core;           use Adi.Core;
with Adi.CSS_Calc;   use Adi.CSS_Calc;
with Adi.CSS_Styles;     use Adi.CSS_Styles;
with Adi.Layout_Util;
with Adi.Widget;         use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget_Styles;  use Adi.Widget_Styles;
with Test_Support;       use Test_Support;

procedure Block_Layout_Test is

   use type Adi.Layout_Util.Edge_Pixels;

   Eps : constant Pixel_Type := 0.01;

   procedure Assert_Close
     (Actual, Expected : Pixel_Type; Message : String) is
   begin
      Assert (abs (Actual - Expected) <= Eps,
              Message & " (got" & Actual'Image
              & ", expected" & Expected'Image & ")");
   end Assert_Close;

   ---------------------------------------------------------------------------
   --  A block container stacks its children; a child that prefers no
   --  height takes none, so it neither covers the container nor pushes
   --  its siblings down.
   ---------------------------------------------------------------------------

   procedure Test_Zero_Height_Children_Take_No_Space is
      Container_H : constant Pixel_Type := 300.0;
      Sized_H     : constant Pixel_Type := 20.0;

      Box    : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Empty1 : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Empty2 : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Sized  : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Sized_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (Float (Sized_H)))), others => <>);
   begin
      Section ("zero-height children in a block container");

      Set_Part_Style (Sized, Main_Part, From (Sized_Rules).Build);

      Add_Child (Box, Empty1);
      Add_Child (Box, Empty2);
      Add_Child (Box, Sized);

      Set_Geometry (Box, (0.0, 0.0, 200.0, Container_H));
      Layout (Box);

      Assert_Close (Get_Preferred_Size (Empty1).Height, 0.0,
                    "an empty label prefers no height");

      Assert_Close (Get_Geometry (Empty1).Height, 0.0,
                    "first empty child keeps its zero height");
      Assert_Close (Get_Geometry (Empty2).Height, 0.0,
                    "second empty child keeps its zero height");

      Assert_Close (Get_Geometry (Empty1).Y, 0.0,
                    "first empty child sits at the content origin");
      Assert_Close (Get_Geometry (Empty2).Y, 0.0,
                    "second empty child sits at the content origin");
      Assert_Close (Get_Geometry (Sized).Y, 0.0,
                    "the sized child follows the empty ones"
                    & " at the content origin");

      Assert_Close (Get_Geometry (Sized).Height, Sized_H,
                    "the sized child keeps its declared height");

      Assert_Close (Get_Geometry (Empty1).Width, 200.0,
                    "a block child spans the content width");
      Assert_Close (Get_Geometry (Sized).Width, 200.0,
                    "a sized block child spans the content width");
   end Test_Zero_Height_Children_Take_No_Space;

   ---------------------------------------------------------------------------
   --  Children with height stack in order, offset by the container's
   --  padding and border.
   ---------------------------------------------------------------------------

   procedure Test_Sized_Children_Stack is
      Pad_Px : constant Pixel_Type := 10.0;
      Kid_H  : constant Pixel_Type := 30.0;

      Box   : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Kid1  : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Kid2  : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Box_Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (Float (Pad_Px)))), others => <>);
      Kid_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (Float (Kid_H)))), others => <>);
   begin
      Section ("sized children stack in a block container");

      Set_Part_Style (Box, Main_Part, From (Box_Rules).Build);
      Set_Part_Style (Kid1, Main_Part, From (Kid_Rules).Build);
      Set_Part_Style (Kid2, Main_Part, From (Kid_Rules).Build);

      Add_Child (Box, Kid1);
      Add_Child (Box, Kid2);

      Set_Geometry (Box, (0.0, 0.0, 200.0, 300.0));
      Layout (Box);

      Assert_Close (Get_Geometry (Kid1).Y, Pad_Px,
                    "first child starts below the padding");
      Assert_Close (Get_Geometry (Kid2).Y, Pad_Px + Kid_H,
                    "second child follows the first");
      Assert_Close (Get_Geometry (Kid1).Height, Kid_H,
                    "first child keeps its declared height");
      Assert_Close (Get_Geometry (Kid2).Height, Kid_H,
                    "second child keeps its declared height");
      Assert_Close (Get_Geometry (Kid1).Width, 200.0 - 2.0 * Pad_Px,
                    "a block child spans the padded content width");
   end Test_Sized_Children_Stack;

   ---------------------------------------------------------------------------
   --  A declared width is the width the child is given. Nothing centres
   --  what is left over: block centring is margin: auto, which Adi does
   --  not support, so a narrow child sits against the content edge.
   ---------------------------------------------------------------------------

   procedure Test_Declared_Width_Is_Honoured is
      Box_W  : constant Pixel_Type := 200.0;
      Kid_W  : constant Pixel_Type := 120.0;
      Left_M : constant Pixel_Type := 16.0;

      Box     : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Narrow  : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Shifted : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Auto    : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Narrow_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (Float (Kid_W)))),
         Height => Set (Size (Px (20.0))),
         others => <>);
      Shifted_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (Float (Kid_W)))),
         Height => Set (Size (Px (20.0))),
         Margin => Set_Margin (CSS_Box (Px (0.0), Px (0.0), Px (0.0),
                                        Px (Float (Left_M)))),
         others => <>);
      Auto_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (20.0))), others => <>);
   begin
      Section ("a declared width in a block container");

      Set_Part_Style (Narrow, Main_Part, From (Narrow_Rules).Build);
      Set_Part_Style (Shifted, Main_Part, From (Shifted_Rules).Build);
      Set_Part_Style (Auto, Main_Part, From (Auto_Rules).Build);

      Add_Child (Box, Narrow);
      Add_Child (Box, Shifted);
      Add_Child (Box, Auto);

      Set_Geometry (Box, (0.0, 0.0, Box_W, 300.0));
      Layout (Box);

      Assert_Close (Get_Geometry (Narrow).Width, Kid_W,
                    "the child takes the width it declares");
      Assert_Close (Get_Geometry (Narrow).X, 0.0,
                    "and sits at the content origin, not centred");

      Assert_Close (Get_Geometry (Shifted).Width, Kid_W,
                    "a left margin does not shrink a declared width");
      Assert_Close (Get_Geometry (Shifted).X, Left_M,
                    "it moves the child in by the margin");

      Assert_Close (Get_Geometry (Auto).Width, Box_W,
                    "a child without a width still spans the content width");
   end Test_Declared_Width_Is_Honoured;

   ---------------------------------------------------------------------------
   --  A percentage width names a fraction of the container's content
   --  box, the same basis a percentage height uses.
   ---------------------------------------------------------------------------

   procedure Test_Percentage_Width_Resolves_Against_The_Content_Box is
      Pad_Px    : constant Pixel_Type := 10.0;
      Box_W     : constant Pixel_Type := 200.0;
      Content_W : constant Pixel_Type := Box_W - 2.0 * Pad_Px;

      Box  : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Half : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Full : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Box_Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (Float (Pad_Px)))), others => <>);
      Half_Rules : constant Style_Rules :=
        (Width  => Set (Size (Pct (50.0))),
         Height => Set (Size (Px (20.0))),
         others => <>);
      Full_Rules : constant Style_Rules :=
        (Width  => Set (Size (Pct (100.0))),
         Height => Set (Size (Px (20.0))),
         others => <>);
   begin
      Section ("a percentage width in a block container");

      Set_Part_Style (Box, Main_Part, From (Box_Rules).Build);
      Set_Part_Style (Half, Main_Part, From (Half_Rules).Build);
      Set_Part_Style (Full, Main_Part, From (Full_Rules).Build);

      Add_Child (Box, Half);
      Add_Child (Box, Full);
      Set_Geometry (Box, (0.0, 0.0, Box_W, 300.0));

      Assert_Close (Get_Preferred_Size (Half).Width, 0.0,
                    "the preferred size leaves a percentage unresolved");

      for Pass in 1 .. 3 loop
         Layout (Box);
         Assert_Close (Get_Geometry (Half).Width, Content_W / 2.0,
                       "pass" & Pass'Image
                       & " takes half of the padded content width");
         Assert_Close (Get_Geometry (Full).Width, Content_W,
                       "pass" & Pass'Image
                       & " fills the padded content width");
      end loop;
   end Test_Percentage_Width_Resolves_Against_The_Content_Box;

   ---------------------------------------------------------------------------
   --  A calc() width resolves its percentage against the same content
   --  box, and a calc() padding takes its em from the widget's font.
   ---------------------------------------------------------------------------

   procedure Test_Calc_Lengths is
      Pad_Px    : constant Pixel_Type := 10.0;
      Box_W     : constant Pixel_Type := 200.0;
      Content_W : constant Pixel_Type := Box_W - 2.0 * Pad_Px;

      Box  : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Less : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Capped : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Box_Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Calc ((+Px (5.0)) * Num (2.0)))), others => <>);
      Less_Rules : constant Style_Rules :=
        (Width  => Set (Size (Calc (+Pct (100.0) - (+Px (30.0))))),
         Height => Set (Size (Px (20.0))),
         others => <>);
      Capped_Rules : constant Style_Rules :=
        (Width  => Set (Size (Calc (Min (+Pct (50.0), +Px (60.0))))),
         Height => Set (Size (Px (20.0))),
         others => <>);
   begin
      Section ("calc() lengths in a block container");

      Set_Part_Style (Box, Main_Part, From (Box_Rules).Build);
      Set_Part_Style (Less, Main_Part, From (Less_Rules).Build);
      Set_Part_Style (Capped, Main_Part, From (Capped_Rules).Build);

      Add_Child (Box, Less);
      Add_Child (Box, Capped);
      Set_Geometry (Box, (0.0, 0.0, Box_W, 300.0));

      Assert_Close (Get_Preferred_Size (Less).Width, 0.0,
                    "the preferred size leaves a calc() with a percentage unresolved");
      Layout (Box);
      Assert_Close (Get_Geometry (Less).Width, Content_W - 30.0,
                    "calc(100% - 30px) is the content width less 30");
      Assert_Close (Get_Geometry (Less).X, Pad_Px, "after a calc() padding");
      Assert_Close (Get_Geometry (Capped).Width, 60.0, "min(50%, 60px) takes the smaller");
      Set_Geometry (Box, (0.0, 0.0, 100.0, 300.0));
      Layout (Box);
      Assert_Close (Get_Geometry (Capped).Width, 40.0, "and follows the container below it");
   end Test_Calc_Lengths;

   ---------------------------------------------------------------------------
   --  min-width and max-width bound the width the child ends up with,
   --  and a minimum above a maximum wins -- CSS 2.1 10.4.
   ---------------------------------------------------------------------------

   procedure Test_Width_Is_Clamped_By_Its_Limits is
      Box_W : constant Pixel_Type := 200.0;

      Box     : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Capped  : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Floored : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Capped_Auto : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Conflict : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));

      Capped_Rules : constant Style_Rules :=
        (Width     => Set (Size (Px (180.0))),
         Max_Width => Set (Size (Px (100.0))),
         Height    => Set (Size (Px (20.0))),
         others    => <>);
      Floored_Rules : constant Style_Rules :=
        (Width     => Set (Size (Px (40.0))),
         Min_Width => Set (Size (Px (90.0))),
         Height    => Set (Size (Px (20.0))),
         others    => <>);
      Capped_Auto_Rules : constant Style_Rules :=
        (Max_Width => Set (Size (Px (150.0))),
         Height    => Set (Size (Px (20.0))),
         others    => <>);
      Conflict_Rules : constant Style_Rules :=
        (Width     => Set (Size (Px (20.0))),
         Min_Width => Set (Size (Px (140.0))),
         Max_Width => Set (Size (Px (60.0))),
         Height    => Set (Size (Px (20.0))),
         others    => <>);
   begin
      Section ("min-width and max-width bound a block child");

      Set_Part_Style (Capped, Main_Part, From (Capped_Rules).Build);
      Set_Part_Style (Floored, Main_Part, From (Floored_Rules).Build);
      Set_Part_Style (Capped_Auto, Main_Part, From (Capped_Auto_Rules).Build);
      Set_Part_Style (Conflict, Main_Part, From (Conflict_Rules).Build);

      Add_Child (Box, Capped);
      Add_Child (Box, Floored);
      Add_Child (Box, Capped_Auto);
      Add_Child (Box, Conflict);

      Set_Geometry (Box, (0.0, 0.0, Box_W, 300.0));
      Layout (Box);

      Assert_Close (Get_Geometry (Capped).Width, 100.0,
                    "max-width caps a declared width");
      Assert_Close (Get_Geometry (Floored).Width, 90.0,
                    "min-width raises a declared width");
      Assert_Close (Get_Geometry (Capped_Auto).Width, 150.0,
                    "max-width caps the width an auto child would fill");
      Assert_Close (Get_Geometry (Conflict).Width, 140.0,
                    "a minimum above the maximum wins");
   end Test_Width_Is_Clamped_By_Its_Limits;

   ---------------------------------------------------------------------------
   --  Measurement and placement read the same width. A child whose
   --  height depends on how wide it is -- a wrapping row here -- has to
   --  be measured at the width it will be given, or the container
   --  reserves room for an arrangement that never happens.
   ---------------------------------------------------------------------------

   procedure Test_A_Child_Is_Measured_At_The_Width_It_Gets is
      Box_W  : constant Pixel_Type := 400.0;
      Chip_W : constant Pixel_Type := 60.0;
      Chip_H : constant Pixel_Type := 22.0;
      Chips  : constant Positive := 3;
      Row_W  : constant Pixel_Type := 100.0;

      --  Wide enough for one chip and no more, so the row is as many
      --  lines deep as it has chips.
      Stacked_H : constant Pixel_Type := Chip_H * Pixel_Type (Chips);

      Box : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Strip : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);

      Row_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Row),
         Flex_Wrap      => Set (Wrap),
         Width          => Set (Size (Px (Float (Row_W)))),
         others         => <>);
      Chip_Rules : constant Style_Rules :=
        (Width       => Set (Size (Px (Float (Chip_W)))),
         Height      => Set (Size (Px (Float (Chip_H)))),
         Flex_Shrink => Set (0.0),
         others      => <>);
   begin
      Section ("a block child is measured at its declared width");

      Set_Part_Style (Strip, Main_Part, From (Row_Rules).Build);
      for K in 1 .. Chips loop
         declare
            Chip : constant Widget_Handle :=
              Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
         begin
            Set_Part_Style (Chip, Main_Part, From (Chip_Rules).Build);
            Add_Child (Strip, Chip);
         end;
      end loop;
      Add_Child (Box, Strip);

      Set_Geometry (Box, (0.0, 0.0, Box_W, 300.0));
      Layout (Box);

      Assert_Close (Get_Geometry (Strip).Width, Row_W,
                    "the row is laid out at its declared width");
      Assert_Close (Get_Geometry (Strip).Height, Stacked_H,
                    "and is as tall as wrapping at that width makes it");

      Assert_Close (Measure_At_Width (Box, Box_W).Height, Stacked_H,
                    "the container measures the row at the same width");
      Assert (Effective_Min_Size_At_Width (Box, Box_W).Height
                >= Stacked_H - Eps,
              "and aggregates its minimum at that width too (got"
              & Effective_Min_Size_At_Width (Box, Box_W).Height'Image & ")");
   end Test_A_Child_Is_Measured_At_The_Width_It_Gets;

   ---------------------------------------------------------------------------
   --  A percentage height names a fraction of the container's content
   --  box. The preferred size has no container to offer, so it measures
   --  the axis as auto and the layout does the resolving -- which is
   --  what keeps the fraction the same however often the layout runs.
   ---------------------------------------------------------------------------

   procedure Test_Percentage_Height_Is_Stable_Across_Passes is
      Box  : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Half : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Half_Rules : constant Style_Rules :=
        (Height => Set (Size (Pct (50.0))), others => <>);
   begin
      Section ("percentage height is stable across layout passes");

      Set_Part_Style (Half, Main_Part, From (Half_Rules).Build);
      Add_Child (Box, Half);
      Set_Geometry (Box, (0.0, 0.0, 200.0, 300.0));

      --  A height the child already carries must not become the basis:
      --  that is what would make each pass shrink the one before it.
      Set_Geometry (Half, (0.0, 0.0, 200.0, 200.0));

      Assert_Close (Get_Preferred_Size (Half).Height, 0.0,
                    "the preferred size leaves a percentage unresolved");

      for Pass in 1 .. 3 loop
         Layout (Box);
         Assert_Close (Get_Geometry (Half).Height, 150.0,
                       "pass" & Pass'Image
                       & " takes half of the container's content height");
      end loop;
   end Test_Percentage_Height_Is_Stable_Across_Passes;

   procedure Test_Full_Percentage_Height_Fills_The_Container is
      Pad_Px : constant Pixel_Type := 10.0;

      Box  : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Full : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Box_Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (Float (Pad_Px)))), others => <>);
      Full_Rules : constant Style_Rules :=
        (Height => Set (Size (Pct (100.0))), others => <>);
   begin
      Section ("100% height fills a block container");

      Set_Part_Style (Box, Main_Part, From (Box_Rules).Build);
      Set_Part_Style (Full, Main_Part, From (Full_Rules).Build);
      Add_Child (Box, Full);
      Set_Geometry (Box, (0.0, 0.0, 200.0, 300.0));

      for Pass in 1 .. 3 loop
         Layout (Box);
         Assert_Close (Get_Geometry (Full).Height, 300.0 - 2.0 * Pad_Px,
                       "pass" & Pass'Image
                       & " fills the padded content height");
      end loop;
   end Test_Full_Percentage_Height_Fills_The_Container;

   ---------------------------------------------------------------------------
   --  The basis is the container's content height whatever gave the
   --  container that height, a declared one or its own content.
   ---------------------------------------------------------------------------

   procedure Test_Percentage_Height_Under_Content_Sized_Parent is
      Anchor_H : constant Pixel_Type := 40.0;

      Outer : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Mid : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Anchor : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Full : constant Widget_Handle :=
        Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle (""));
      Anchor_Rules : constant Style_Rules :=
        (Height => Set (Size (Px (Float (Anchor_H)))), others => <>);
      Full_Rules : constant Style_Rules :=
        (Height => Set (Size (Pct (100.0))), others => <>);
   begin
      Section ("100% height under a content-sized parent");

      Set_Part_Style (Anchor, Main_Part, From (Anchor_Rules).Build);
      Set_Part_Style (Full, Main_Part, From (Full_Rules).Build);
      Add_Child (Mid, Anchor);
      Add_Child (Mid, Full);
      Add_Child (Outer, Mid);
      Set_Geometry (Outer, (0.0, 0.0, 200.0, 300.0));

      for Pass in 1 .. 3 loop
         Layout (Outer);
         Assert_Close (Get_Geometry (Mid).Height, Anchor_H,
                       "pass" & Pass'Image
                       & ": the middle container takes its content height,"
                       & " which the percentage child does not inflate");
         Assert_Close (Get_Geometry (Full).Height, Anchor_H,
                       "pass" & Pass'Image
                       & ": the percentage resolves against that height");
      end loop;
   end Test_Percentage_Height_Under_Content_Sized_Parent;

   ---------------------------------------------------------------------------
   --  Lengths at the bottom of their range: a content box and a size are
   --  no less than nothing (CSS Sizing 3, 3.3; CSS Values 4, 10.12).
   ---------------------------------------------------------------------------

   Child_Rules : constant Style_Rules :=
     (Width       => Set (Size (Px (24.0))),
      Height      => Set (Size (Px (24.0))),
      Flex_Shrink => Set (Flex_Shrink_Value (0.0)),
      others      => <>);

   --  Where a box styled Rules, at Geom, puts a child styled Kid.
   function Placed
     (Rules : Style_Rules;
      Geom  : Rectangle;
      Kid   : Style_Rules := Child_Rules) return Rectangle
   is
      Box   : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Child : constant Widget_Handle :=
        Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
   begin
      Set_Part_Style (Box, Main_Part, From (Rules).Build);
      Set_Part_Style (Child, Main_Part, From (Kid).Build);
      Add_Child (Box, Child);
      Set_Geometry (Box, Geom);
      Layout (Box);
      return Get_Geometry (Child);
   end Placed;

   procedure Test_Padding_Larger_Than_The_Box is
      Geom : constant Rectangle := (50.0, 50.0, 10.0, 10.0);
      Pad  : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (20.0))), others => <>);
      Rules : Style_Rules := Pad;
   begin
      Section ("padding larger than the box");

      Assert (Placed (Rules, Geom) = (70.0, 70.0, 24.0, 24.0),
              "a block child starts at the padding");
      Rules.Direction := Set (Dir_RTL);
      Assert (Placed (Rules, Geom) = (46.0, 70.0, 24.0, 24.0),
              "or ends there right to left");

      Rules := Pad;
      Rules.Display := Set (Grid);
      Assert (Placed (Rules, Geom) = (70.0, 70.0, 24.0, 24.0),
              "so does a grid child");
      Assert (Placed (Rules, Geom, (Width  => Set (Size (Pct (100.0))),
                                    others => <>)).Width = 0.0,
              "a percentage of nothing is nothing");
      declare
         Box   : constant Widget_Handle :=
           Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
         Child : constant Widget_Handle :=
           Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      begin
         Set_Part_Style (Box, Main_Part, From (Rules).Build);
         Set_Part_Style (Child, Main_Part, From (Child_Rules).Build);
         Add_Child (Box, Child);
         Set_Geometry (Box, Geom);
         Layout (Box);
         Assert (Get_Geometry (Box) = (50.0, 50.0, 10.0, 64.0),
                 "a grid grows to its row and both paddings");
      end;

      Rules := Pad;
      Rules.Display := Set (Flex);
      Rules.Justify_Content := Set (Center);
      Rules.Align_Items := Set (Flex_End);
      Assert (Placed (Rules, Geom) = (58.0, 46.0, 24.0, 24.0),
              "a flex child centres on and ends at the empty content box");
   end Test_Padding_Larger_Than_The_Box;

   ---------------------------------------------------------------------------
   --  A border box is no smaller than its padding and border, whatever
   --  size it is given (CSS Sizing 3, 3.3; CSS Flexbox 9.7), and its
   --  neighbours stand clear of it.
   ---------------------------------------------------------------------------

   procedure Test_Border_Box_Holds_Its_Padding is
      Tiny : constant Style_Rules :=
        (Width       => Set (Size (Px (10.0))),
         Height      => Set (Size (Px (10.0))),
         Padding     => Set (CSS_Box (Px (20.0))),
         Flex_Shrink => Set (Flex_Shrink_Value (0.0)),
         others      => <>);
      Next_Rules : constant Style_Rules :=
        (Width => Set (Size (Px (20.0))), Height => Set (Size (Px (20.0))),
         others => <>);

      --  A Tiny-like child and the one after it in a Parent-styled box
      --  of 200 by 100 at the origin.
      procedure Check
        (Parent, Kid  : Style_Rules;
         First, Second : Rectangle;
         Message      : String;
         Next         : Style_Rules := Next_Rules)
      is
         Box : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
         A   : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
         B   : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      begin
         Set_Part_Style (Box, Main_Part, From (Parent).Build);
         Set_Part_Style (A, Main_Part, From (Kid).Build);
         Set_Part_Style (B, Main_Part, From (Next).Build);
         Add_Child (Box, A);
         Add_Child (Box, B);
         Set_Geometry (Box, (0.0, 0.0, 200.0, 100.0));
         Layout (Box);
         Assert (Get_Geometry (A) = First and then Get_Geometry (B) = Second,
                 Message & " (got" & Get_Geometry (A)'Image & ","
                 & Get_Geometry (B)'Image & ")");
      end Check;

      Flex_Row : constant Style_Rules :=
        (Display => Set (Flex), Align_Items => Set (Flex_Start), others => <>);
      Column_Rules : constant Style_Rules :=
        (Flex_Row with delta Flex_Direction => Set (Column));
      Grid_Rules : constant Style_Rules :=
        (Display => Set (Grid), Grid_Columns => Set (Grid_Columns_Value (2)),
         others => <>);
      Shrinks : constant Style_Rules :=
        (Width      => Set (Size (Px (150.0))),
         Padding    => Set (CSS_Box (Px (45.0))),
         Overflow_X => Set (Overflow_Hidden),
         Overflow_Y => Set (Overflow_Hidden),
         others     => <>);
      Between : constant Style_Rules :=
        (Position => Set (Absolute),
         Left     => Set_Left (Inset (Px (95.0))),
         Right    => Set_Right (Inset (Px (95.0))),
         Padding  => Set (CSS_Box (Px (20.0))),
         others   => <>);
      Shares : constant Style_Rules :=
        (Flex_Grow  => Set (Flex_Grow_Value (1.0)),
         Flex_Basis => Set (Basis (Px (0.0))), others => <>);
      Alone : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Roomy : constant Style_Rules :=
        (Tiny with delta Width => Set (Size (Px (60.0))), Height => Set (Size (Px (50.0))));
   begin
      Section ("a border box holds its padding and border");

      Set_Part_Style (Alone, Main_Part, From (Tiny).Build);
      Assert (Get_Preferred_Size (Alone) = (40.0, 40.0), "asked what it prefers");

      Check ((others => <>), Tiny, (0.0, 0.0, 40.0, 40.0), (0.0, 40.0, 20.0, 20.0),
             "block");
      Check ((Direction => Set (Dir_RTL), others => <>), Tiny,
             (160.0, 0.0, 40.0, 40.0), (180.0, 40.0, 20.0, 20.0), "block, rtl");
      Check ((others => <>),
             (Tiny with delta Margin => Set_Margin (Zero_Margin, Auto_Margin,
                                                    Zero_Margin, Auto_Margin)),
             (80.0, 0.0, 40.0, 40.0), (0.0, 40.0, 20.0, 20.0), "block, auto margins");
      Check (Flex_Row, Tiny, (0.0, 0.0, 40.0, 40.0), (40.0, 0.0, 20.0, 20.0), "row");
      Check ((Flex_Row with delta Direction => Set (Dir_RTL)), Tiny,
             (160.0, 0.0, 40.0, 40.0), (140.0, 0.0, 20.0, 20.0), "row, rtl");
      Check (Column_Rules, Tiny, (0.0, 0.0, 40.0, 40.0), (0.0, 40.0, 20.0, 20.0),
             "column");
      Check (Column_Rules,
             (Padding => Set (CSS_Box (Px (20.0))), Max_Height => Set (Size (Px (10.0))),
              others  => <>),
             (0.0, 0.0, 40.0, 40.0), (0.0, 40.0, 20.0, 20.0), "column, over max-height");
      Check (Grid_Rules, Tiny, (0.0, 0.0, 40.0, 40.0), (100.0, 0.0, 20.0, 20.0),
             "grid");
      Check (Flex_Row,
             (Tiny with delta Width => Set (Size (Px (100.0))),
                              Max_Width => Set (Size (Px (10.0)))),
             (0.0, 0.0, 40.0, 40.0), (40.0, 0.0, 20.0, 20.0), "over max-width");
      Check (Flex_Row, Shrinks, (0.0, 0.0, 90.0, 90.0), (90.0, 0.0, 150.0, 20.0),
             "and flex-shrink",
             Next => (Next_Rules with delta Width => Set (Size (Px (150.0))),
                                              Flex_Shrink => Set (Flex_Shrink_Value (0.0))));
      Check ((others => <>),
             (Tiny with delta Position => Set (Absolute), Right => Set_Right (Inset (Px (0.0))),
                              Bottom => Set_Bottom (Inset (Px (0.0)))),
             (160.0, 60.0, 40.0, 40.0), (0.0, 0.0, 20.0, 20.0),
             "absolute, against its right and bottom edges");
      Check ((others => <>), Between, (95.0, 0.0, 40.0, 40.0), (0.0, 0.0, 20.0, 20.0),
             "absolute, between two insets");
      Check ((Direction => Set (Dir_RTL), others => <>), Between,
             (65.0, 0.0, 40.0, 40.0), (180.0, 0.0, 20.0, 20.0),
             "absolute, between two insets, rtl");
      Check ((others => <>), (Tiny with delta Height => Set (Size (Pct (5.0)))),
             (0.0, 0.0, 40.0, 40.0), (0.0, 40.0, 20.0, 20.0), "a percentage height");
      Check (Grid_Rules, (Tiny with delta Align_Self   => Set (Align_Self_Value'(Center)),
                                          Justify_Self => Set_Justify_Self (Justify_Center)),
             (30.0, 30.0, 40.0, 40.0), (100.0, 0.0, 20.0, 100.0), "centred in a grid cell",
             Next => (Next_Rules with delta Height => Set (Size (Px (100.0)))));
      Check (Flex_Row, (Shares with delta Padding => Set (CSS_Box (Px (20.0)))),
             (0.0, 0.0, 120.0, 40.0), (120.0, 0.0, 80.0, 0.0),
             "a flex base of nothing", Next => Shares);
      Check (Flex_Row, Roomy, (0.0, 0.0, 60.0, 50.0), (60.0, 0.0, 20.0, 20.0),
             "with room to spare nothing changes");
   end Test_Border_Box_Holds_Its_Padding;

   procedure Test_Negative_Lengths is
      Geom : constant Rectangle := (0.0, 0.0, 200.0, 100.0);
      Neg  : constant Length_Value := Calc (+Px (10.0) - (+Px (40.0)));
      Row  : constant Style_Rules := (Display => Set (Flex), others => <>);
      Rules, Kid : Style_Rules;
   begin
      Section ("a calc() that comes out negative");

      Kid := Child_Rules;
      Kid.Width := Set (Size (Neg));
      Assert (Placed (Row, Geom, Kid) = (0.0, 0.0, 0.0, 24.0), "a width is zero");
      Kid := Child_Rules;
      Kid.Height := Set (Size (Neg));
      Assert (Placed ((others => <>), Geom, Kid) = (0.0, 0.0, 24.0, 0.0), "a height is zero");
      Kid := Child_Rules;
      Kid.Flex_Basis := Set (Basis (Neg));
      Assert (Placed (Row, Geom, Kid).Width = 0.0, "a flex basis is zero");
      declare
         Box  : constant Widget_Handle :=
           Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
         Kids : constant array (1 .. 2) of Widget_Handle :=
           [others => Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle)];
         Grow : Style_Rules := (Flex_Grow => Set (Flex_Grow_Value (1.0)), others => <>);
      begin
         Set_Part_Style (Box, Main_Part, From (Row).Build);
         Grow.Flex_Basis := Set (Basis (Neg));
         Set_Part_Style (Kids (1), Main_Part, From (Grow).Build);
         Grow.Flex_Basis := Set (Basis (Px (0.0)));
         Set_Part_Style (Kids (2), Main_Part, From (Grow).Build);
         Add_Child (Box, Kids (1));
         Add_Child (Box, Kids (2));
         Set_Geometry (Box, Geom);
         Layout (Box);
         Assert (Get_Geometry (Kids (1)).Width = 100.0
                   and then Get_Geometry (Kids (2)).Width = 100.0,
                 "and grows as one of 0 does");
      end;
      Kid := Child_Rules;
      Kid.Max_Width := Set (Size (Neg));
      Assert (Placed (Row, Geom, Kid).Width = 0.0, "a maximum is zero");
      Kid.Min_Width := Set (Size (Px (60.0)));
      Assert (Placed (Row, Geom, Kid).Width = 60.0, "and a minimum above it wins");
      Kid := Child_Rules;
      Kid.Min_Width := Set (Size (Neg));
      Assert (Placed (Row, Geom, Kid).Width = 24.0, "a minimum is zero");

      Rules := Row;
      Rules.Padding := Set (CSS_Box (Neg));
      Assert (Placed (Rules, Geom) = (0.0, 0.0, 24.0, 24.0), "a padding is zero");
      Assert (Adi.Layout_Util.Get_Row_Gap (Gap (Neg, Px (3.0))) = 0.0
                and then Adi.Layout_Util.Get_Column_Gap (Gap (Px (3.0), Neg)) = 0.0
                and then Adi.Layout_Util.Font_Length_To_Px (Neg) = 0.0,
              "so are a gap and a font size");
      Assert (Adi.Layout_Util.Border_To_Pixels ((Kind => Gap_Uniform, All_Edges => Neg))
                  = Adi.Layout_Util.Zero_Edges
                and then Adi.Layout_Util.Resolve_Border_Radius_Px
                           ((Kind => Gap_Uniform, All_Corners => Neg)) = (others => 0.0),
              "a border width and a radius");

      Kid := Child_Rules;
      Kid.Margin := Set_Margin (CSS_Box (Neg));
      Assert (Placed (Row, Geom, Kid) = (-30.0, -30.0, 24.0, 24.0), "a margin stays negative");
      Assert (Adi.Layout_Util.Outer_Size
                ((-36.0, 3.0), Adi.Layout_Util.Zero_Edges, Adi.Layout_Util.Zero_Edges)
                = (0.0, 3.0),
              "though margins that outweigh the content leave no less than nothing");
      Kid := Child_Rules;
      Kid.Position := Set (Relative);
      Kid.Left := Set_Left (Inset (Neg));
      Assert (Placed (Row, Geom, Kid) = (-30.0, 0.0, 24.0, 24.0), "and so does an offset");
   end Test_Negative_Lengths;

   --  min-height and max-height bound a child's height, and with it the
   --  parent measured around it -- CSS 2.1 10.7.
   procedure Test_Height_Is_Limited is
      Stack  : constant Style_Rules := (others => <>);
      Column_Rules : constant Style_Rules :=
        (Display => Set (Flex), Flex_Direction => Set (Column), others => <>);
      Row_Rules    : constant Style_Rules :=
        (Display => Set (Flex), Align_Items => Set (Flex_Start), others => <>);

      --  Kid, over content 30 high, and a box 10 high in a Middle box of
      --  a 200 by 100 one.
      procedure Check
        (Name : String; Middle, Kid : Style_Rules; Kid_H, Middle_H : Pixel_Type;
         Held : Style_Rules := (Height => Set (Size (Px (30.0))),
                                Min_Height => Set (Size (Px (30.0))), others => <>);
         Held_H : Pixel_Type := 30.0)
      is
         Boxes : array (1 .. 5) of Widget_Handle :=
           [others => Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle)];
         Rules : constant array (1 .. 5) of Style_Rules :=
           [Stack, Middle, Kid, Held, (Height => Set (Size (Px (10.0))), others => <>)];
      begin
         for I in Boxes'Range loop
            Set_Part_Style (Boxes (I), Main_Part, From (Rules (I)).Build);
         end loop;
         Add_Child (Boxes (3), Boxes (4));
         Add_Child (Boxes (2), Boxes (3));
         Add_Child (Boxes (2), Boxes (5));
         Add_Child (Boxes (1), Boxes (2));
         Set_Geometry (Boxes (1), (0.0, 0.0, 200.0, 100.0));
         for Pass in 1 .. 2 loop
            Layout (Boxes (1));
            Assert_Close (Get_Geometry (Boxes (3)).Height, Kid_H, Name & ", pass" & Pass'Image);
            Assert_Close (Get_Geometry (Boxes (2)).Height, Middle_H, Name & ", its parent");
            Assert_Close (Get_Geometry (Boxes (4)).Height, Held_H, Name & ", its content");
         end loop;
         Destroy (Boxes (1));
      end Check;

      function Limits (Low, High : Length_Value) return Style_Rules is
        (Min_Height => Set (Size (Low)), Max_Height => Set (Size (High)), others => <>);
      Tall : constant Style_Rules := (Height => Set (Size (Px (80.0))), others => <>);
   begin
      Section ("a child's height is clamped by its limits");

      Check ("min-height", Stack, (Min_Height => Set (Size (Px (50.0))), others => <>), 50.0, 60.0);
      Check ("max-height", Stack, (Max_Height => Set (Size (Px (20.0))), others => <>), 20.0, 30.0);
      Check ("the minimum wins", Stack, Limits (Px (40.0), Px (20.0)), 40.0, 50.0);
      Check ("over a declared height", Stack,
             (Limits (Px (0.0), Px (25.0)) with delta Height => Set (Size (Px (60.0)))),
             25.0, 35.0);
      Check ("not below its padding", Stack,
             (Limits (Px (0.0), Px (5.0)) with delta Padding => Set (CSS_Box (Px (15.0)))),
             30.0, 40.0);
      Check ("a percentage min-height", Tall, Limits (Pct (50.0), Pct (90.0)), 40.0, 80.0);
      Check ("a percentage max-height", Tall, Limits (Px (0.0), Pct (25.0)), 20.0, 80.0);
      Check ("a percentage of a content-sized parent", Stack, Limits (Px (0.0), Pct (50.0)),
             20.0, 40.0);
      Check ("in a column", Column_Rules, Limits (Px (0.0), Px (20.0)), 20.0, 30.0);
      Check ("a minimum in a column", Column_Rules, Limits (Px (50.0), Px (60.0)), 50.0, 60.0);
      Check ("in a row", Row_Rules, Limits (Px (0.0), Px (20.0)), 20.0, 20.0);
      Check ("a flex container fills it", Stack,
             (Row_Rules with delta Align_Items => Set (Stretch), Min_Height => Set (Size (Px (50.0)))),
             50.0, 60.0, Held => (Width => Set (Size (Px (20.0))), others => <>), Held_H => 50.0);
   end Test_Height_Is_Limited;

begin
   Start_Suite ("Block Layout Test");

   Test_Zero_Height_Children_Take_No_Space;
   Test_Sized_Children_Stack;
   Test_Declared_Width_Is_Honoured;
   Test_Percentage_Width_Resolves_Against_The_Content_Box;
   Test_Calc_Lengths;
   Test_Width_Is_Clamped_By_Its_Limits;
   Test_A_Child_Is_Measured_At_The_Width_It_Gets;
   Test_Percentage_Height_Is_Stable_Across_Passes;
   Test_Full_Percentage_Height_Fills_The_Container;
   Test_Percentage_Height_Under_Content_Sized_Parent;
   Test_Padding_Larger_Than_The_Box;
   Test_Border_Box_Holds_Its_Padding;
   Test_Negative_Lengths;
   Test_Height_Is_Limited;

   Finish;
end Block_Layout_Test;
