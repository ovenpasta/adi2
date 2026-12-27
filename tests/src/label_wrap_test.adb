pragma Ada_2022;

with Ada.Text_IO;        use Ada.Text_IO;
with Adi.App;
with Adi.Core;           use Adi.Core;
with Adi.CSS_Styles;     use Adi.CSS_Styles;
with Adi.Image;
with Adi.Widget;         use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Image;
with Adi.Widget.Label;
with Adi.Widget_Styles;  use Adi.Widget_Styles;
with Test_Support;

procedure Label_Wrap_Test is
   A          : Adi.App.App;

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Label.Label_Handle;

   procedure Check (Name : String; Cond : Boolean) is
   begin
      Test_Support.Assert (Cond, Name);
   end Check;

   function Wrap_Label_Parts return Part_Style_Array is
      Lbl_Rules : constant Style_Rules :=
        (Text_Wrap_Mode => Set (TWM_Wrap),
         Font_Size      => Set_Font (Px (20)),
         others         => <>);
   begin
      return [Main_Part  => (Style => From (Lbl_Rules).Build, Enabled => True),
              others     => <>];
   end Wrap_Label_Parts;

   --  Wrap-enabled label with an explicit large icon column so the
   --  text-column shrink (label width − icon − gap) is clearly visible
   --  in the wrap result.
   function Wrap_Label_With_Icon_Parts return Part_Style_Array is
      Lbl_Rules : constant Style_Rules :=
        (Text_Wrap_Mode => Set (TWM_Wrap),
         Font_Size      => Set_Font (Px (20)),
         Gap            => Set (Gap (Px (8.0))),
         others         => <>);
      Icon_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (60.0))),
         Height => Set (Size (Px (60.0))),
         others => <>);
   begin
      return [Main_Part => (Style => From (Lbl_Rules).Build, Enabled => True),
              Icon_Part => (Style => From (Icon_Rules).Build, Enabled => True),
              others    => <>];
   end Wrap_Label_With_Icon_Parts;

   function Column_Box_Parts (W : Float) return Part_Style_Array is
      Box_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Align_Items    => Set (Stretch),
         Width          => Set (Size (Px (W))),
         others         => <>);
   begin
      return [Main_Part  => (Style => From (Box_Rules).Build, Enabled => True),
              others     => <>];
   end Column_Box_Parts;

   Long_Text : constant String :=
     "Same product. Same customers. Same hardware. New front-end.";

begin
   A.Init;
   Test_Support.Start_Suite ("Label_Wrap_Test");
   New_Line;

   ----------------------------------------------------------------------
   --  First layout: a label that has never been laid out is a fresh
   --  child of a column whose width comes from its grandparent. The
   --  parent must hand it a slot tall enough for the wrapped text on
   --  that very first pass -- the shape a slide deck hits when it
   --  navigates to a new slide. The label itself reports its
   --  unconstrained size; the container is what discovers the wrap, by
   --  asking how tall it is at the width it assigns.
   ----------------------------------------------------------------------

   Put_Line ("--- wrapped height on the first layout ---");
   declare
      Grandparent : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Parent      : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl         : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle (Long_Text);

      Single_Line_H : Pixel_Type;
      Laid_Out_H    : Pixel_Type;
   begin
      Set_Part_Styles (Lbl, Wrap_Label_Parts);

      --  Unconstrained, the label wants one line.
      Single_Line_H := Get_Preferred_Size (Lbl).Height;
      Put_Line
        ("  unconstrained height: " & Pixel_Type'Image (Single_Line_H));

      Set_Part_Styles (Grandparent, Column_Box_Parts (200.0));
      Set_Part_Styles (Parent,      Column_Box_Parts (200.0));
      Add_Child (Grandparent, Parent);
      Add_Child (Parent,      Lbl);

      Set_Geometry (Grandparent, (0.0, 0.0, 200.0, 600.0));
      Layout (Grandparent);

      Laid_Out_H := Get_Geometry (Lbl).Height;
      Put_Line ("  laid-out height: " & Pixel_Type'Image (Laid_Out_H));

      Check
        ("the first layout already gives the label room for the wrapped "
         & "text, without it having been laid out before",
         Laid_Out_H > Single_Line_H);
   end;

   New_Line;

   ----------------------------------------------------------------------
   --  Icon-aware wrap: when a label carries an icon, the text column is
   --  narrower than the label's full width by (icon-width + gap).  The
   --  wrap pass must use the text-column width or the second line packs
   --  more glyphs than the renderer can fit, and the tail clips off the
   --  right edge ("…runtime to [ship]" with "ship" missing).
   ----------------------------------------------------------------------

   Put_Line ("--- icon-aware wrap width ---");
   declare
      Parent     : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl_Plain  : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle (Long_Text);
      Lbl_Iconed : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle (Long_Text);

      Plain_H, Iconed_H : Pixel_Type;
   begin
      Set_Part_Styles (Parent,     Column_Box_Parts (260.0));
      Set_Part_Styles (Lbl_Plain,  Wrap_Label_Parts);
      Set_Part_Styles (Lbl_Iconed, Wrap_Label_With_Icon_Parts);

      --  Give one label an icon so its main row reserves icon+gap.
      --  Using Create_Empty gives us a non-null Image — Label.Measure_Content
      --  uses Default_Icon_Size when the image returns 0×0 from Get_Size,
      --  so the wrap pass sees a non-trivial icon column even without
      --  loaded pixel data.
      Adi.Widget.Label.Set_Icon
        (Adi.Widget.Label.Try_As_Label (Lbl_Iconed),
         Test_Support.Keep (Adi.Image.Create_Empty));

      Add_Child (Parent, Lbl_Plain);
      Add_Child (Parent, Lbl_Iconed);
      Set_Geometry (Parent, (0.0, 0.0, 260.0, 800.0));

      Plain_H  := Measure_At_Width (Lbl_Plain, 260.0).Height;
      Iconed_H := Measure_At_Width (Lbl_Iconed, 260.0).Height;

      Put_Line ("  plain label height : " & Pixel_Type'Image (Plain_H));
      Put_Line ("  iconed label height: " & Pixel_Type'Image (Iconed_H));

      Check
        ("Iconed label wraps to MORE lines than plain (icon column is "
         & "subtracted from wrap width, so the same text needs an extra line)",
         Iconed_H > Plain_H);

      --  The icon is 60px tall, so a taller result could come from the
      --  icon alone: require more than that to prove the extra line.
      Check
        ("the extra height is wrapped text, not just the icon's own size",
         Iconed_H > 60.0 + 0.5);
   end;

   New_Line;

   ----------------------------------------------------------------------
   --  Reflow on widen: a wrapping label in a row that is squeezed until the text wraps must go back to one line when the row grows again.
   ----------------------------------------------------------------------

   Put_Line ("--- reflow when the row widens again ---");
   declare
      Bar : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle (Long_Text);

      Bar_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Row),
         Align_Items    => Set (Center),
         others         => <>);

      function Height_At (W : Pixel_Type) return Pixel_Type is
      begin
         Set_Geometry (Bar, (0.0, 0.0, W, 80.0));
         Layout (Bar);
         return Get_Geometry (Lbl).Height;
      end Height_At;

      Wide_H, Narrow_H, Again_H, One_Line_H : Pixel_Type;
   begin
      Set_Part_Style (Bar, Main_Part, From (Bar_Rules).Build);
      Set_Part_Styles (Lbl, Wrap_Label_Parts);
      Add_Child (Bar, Lbl);

      --  What one line costs, with nothing constraining the label.
      One_Line_H := Get_Preferred_Size (Lbl).Height;

      Wide_H   := Height_At (900.0);
      Narrow_H := Height_At (420.0);
      Again_H  := Height_At (900.0);

      Put_Line ("  one line: " & Pixel_Type'Image (One_Line_H));
      Put_Line ("  height at 900: " & Pixel_Type'Image (Wide_H));
      Put_Line ("  height at 420: " & Pixel_Type'Image (Narrow_H));
      Put_Line ("  height back at 900: " & Pixel_Type'Image (Again_H));

      Check ("a row wide enough for the title keeps it on one line",
             abs (Wide_H - One_Line_H) < 0.5);
      Check ("squeezing the row wraps the title onto more lines",
             Narrow_H > Wide_H + 0.5);
      Check ("widening the row again unwraps the title",
             abs (Again_H - Wide_H) < 0.5);
   end;

   New_Line;

   Put_Line ("--- white-space: nowrap text is aligned in a taller label ---");
   declare
      Lbl   : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("Hi");
      Rules : constant Style_Rules :=
        (White_Space => Set (WS_NoWrap), Text_Align => Set (Text_Center), others => <>);
   begin
      Set_Part_Style (Lbl, Main_Part, From (Rules).Build);
      Set_Geometry (Lbl, (0.0, 0.0, 200.0, 60.0));
      Layout (Lbl);
      Update (Lbl);
      Check ("text-align: center centres it",
             abs (Get_Items_For_Part (Lbl, Label_Part).First_Element.Text_Offset_X
                  - (200.0 - Get_Preferred_Size (Lbl).Width) / 2.0) < 1.0);
   end;

   Put_Line ("--- a label smaller than its padding ---");
   declare
      Lbl   : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("Hi");
      Rules : constant Style_Rules :=
        (Padding => Set (CSS_Box (Px (20.0))), others => <>);
   begin
      Set_Part_Style (Lbl, Main_Part, From (Rules).Build);
      Set_Geometry (Lbl, (0.0, 0.0, 10.0, 10.0));
      Layout (Lbl);
      Check ("it is laid out, its content box no less than nothing",
             Get_Geometry (Lbl).Width = 10.0);
   end;

   declare
      --  Where a 24 px icon lands: the content box is a point at 70, 70.
      procedure Check_Icon
        (Justify   : Justify_Content_Value;
         Align     : Align_Items_Value;
         X, Y      : Pixel_Type;
         Direction : Flex_Direction_Value := Row;
         Inline    : Direction_Value := Dir_LTR)
      is
         Lbl   : constant Widget_Handle := +Adi.Widget.Label.Create_Handle ("");
         Rules : constant Style_Rules :=
           (Display         => Set (Flex),
            Flex_Direction  => Set (Direction),
            Justify_Content => Set (Justify),
            Align_Items     => Set (Align),
            Direction       => Set (Inline),
            Padding         => Set (CSS_Box (Px (20.0))),
            others          => <>);
         Icon_Rules : constant Style_Rules :=
           (Width  => Set (Size (Px (24.0))),
            Height => Set (Size (Px (24.0))),
            others => <>);
      begin
         Set_Part_Style (Lbl, Main_Part, From (Rules).Build);
         Set_Part_Style (Lbl, Icon_Part, From (Icon_Rules).Build);
         Adi.Widget.Label.Set_Icon
           (Adi.Widget.Label.Try_As_Label (Lbl),
            Test_Support.Keep (Adi.Image.Create_Empty));
         Set_Geometry (Lbl, (50.0, 50.0, 10.0, 10.0));
         Layout (Lbl);
         Update (Lbl);
         Check ("its icon, " & Direction'Image & " " & Inline'Image & " "
                & Justify'Image & " " & Align'Image,
                Get_Items_For_Part (Lbl, Icon_Part).First_Element.Geometry
                  = (X, Y, 24.0, 24.0));
      end Check_Icon;
   begin
      Check_Icon (Flex_Start, Flex_Start, 70.0, 70.0);
      Check_Icon (Center, Center, 58.0, 58.0);
      Check_Icon (Flex_End, Flex_End, 46.0, 46.0);
      Check_Icon (Center, Flex_End, 46.0, 58.0, Column);
      Check_Icon (Flex_End, Center, 58.0, 46.0, Column);
      Check_Icon (Flex_Start, Flex_Start, 46.0, 70.0, Inline => Dir_RTL);
      Check_Icon (Center, Flex_Start, 58.0, 70.0, Inline => Dir_RTL);
      Check_Icon (Flex_End, Flex_Start, 70.0, 70.0, Inline => Dir_RTL);
      Check_Icon (Flex_Start, Flex_End, 70.0, 70.0, Column, Dir_RTL);
   end;

   New_Line;

   ----------------------------------------------------------------------
   --  A grid measures a wrapping cell at the width that cell will
   --  actually be rendered at -- its own declared width when it has one,
   --  the track width otherwise -- and a declared height still wins over
   --  whatever the text measures.
   ----------------------------------------------------------------------

   Put_Line ("--- grid measures a wrapping cell at its real width ---");
   declare
      --  One Main_Part style per case: wrap and font size have to travel
      --  with the declared size, or setting the size again would drop
      --  them and the text would not wrap at all.
      function Kid_Rules
        (Width_Px  : Pixel_Type := -1.0;
         Height_Px : Pixel_Type := -1.0) return Style_Rules
      is
         R : Style_Rules :=
           (Text_Wrap_Mode => Set (TWM_Wrap),
            Font_Size      => Set_Font (Px (20)),
            others         => <>);
      begin
         if Width_Px > 0.0 then
            R.Width := Set (Size (Px (Float (Width_Px))));
         end if;
         if Height_Px > 0.0 then
            R.Height := Set (Size (Px (Float (Height_Px))));
         end if;
         return R;
      end Kid_Rules;

      function Grid_Height (Child_Rules : Style_Rules) return Pixel_Type is
         Host : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
         Kid  : constant Widget_Handle :=
           +Adi.Widget.Label.Create_Handle (Long_Text);
         Host_Rules : constant Style_Rules :=
           (Display            => Set (Adi.CSS_Styles.Grid),
            Grid_Columns       => Set (Grid_Columns_Value (1)),
            Grid_Column_Tracks =>
              Set (Track_List ([1 => Length_Track (Px (300.0))])),
            others             => <>);
      begin
         Set_Part_Style (Host, Main_Part, From (Host_Rules).Build);
         Set_Part_Style (Kid, Main_Part, From (Child_Rules).Build);
         Add_Child (Host, Kid);

         --  Short host: the row grows to what the cell needs, and the
         --  grid grows with it, so the host's height is the measurement.
         Set_Geometry (Host, (0.0, 0.0, 300.0, 10.0));
         Layout (Host);
         return Get_Geometry (Host).Height;
      end Grid_Height;

      --  The text's height at Width, outside any grid.
      function Text_Height (Width : Pixel_Type) return Pixel_Type is
         Lbl : constant Widget_Handle := +Adi.Widget.Label.Create_Handle (Long_Text);
      begin
         Set_Part_Style (Lbl, Main_Part, From (Kid_Rules).Build);
         return Measure_At_Width (Lbl, Width).Height;
      end Text_Height;

      Full    : constant Pixel_Type := Grid_Height (Kid_Rules);
      Narrow  : constant Pixel_Type := Grid_Height (Kid_Rules (Width_Px => 100.0));
      Fixed_H : constant Pixel_Type := Grid_Height (Kid_Rules (Height_Px => 30.0));
   begin
      Put_Line ("  grid height: full=" & Pixel_Type'Image (Full)
                & " child width:100px=" & Pixel_Type'Image (Narrow)
                & " child height:30px=" & Pixel_Type'Image (Fixed_H));

      Check ("a wrapping cell is as tall as its text at the track's width",
             abs (Full - Text_Height (300.0)) < 0.5);
      Check ("one with a width of its own, as its text at that width",
             abs (Narrow - Text_Height (100.0)) < 0.5 and then Narrow > Full + 0.5);
      Check ("a declared height survives the width-constrained measurement",
             abs (Fixed_H - 30.0) < 0.5);
   end;

   New_Line;

   ----------------------------------------------------------------------
   --  Squeezed past the point where the text can wrap any further, a
   --  label reports the height it will actually have. Words do not
   --  break, so below the widest word the line count stops falling --
   --  and a container that believed otherwise grew to fit lines that
   --  never get drawn.
   ----------------------------------------------------------------------

   Put_Line ("--- squeezed narrower than its widest word ---");
   declare
      Bar : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
      Lbl : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle ("Material Demo (Dark)");
      Bar_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Row),
         Align_Items    => Set (Center),
         others         => <>);
   begin
      Set_Part_Style (Bar, Main_Part, From (Bar_Rules).Build);
      Set_Part_Styles (Lbl, Wrap_Label_With_Icon_Parts);
      Adi.Widget.Label.Set_Icon
        (Adi.Widget.Label.Try_As_Label (Lbl),
         Test_Support.Keep (Adi.Image.Create_Empty));
      Add_Child (Bar, Lbl);

      Set_Geometry (Bar, (0.0, 0.0, 100.0, 80.0));
      Layout (Bar);

      declare
         Squeezed : constant Pixel_Type := Measure_At_Width (Lbl, 100.0).Height;
         Real_H   : constant Pixel_Type := Get_Geometry (Lbl).Height;
         At_Own_W : constant Pixel_Type :=
           Measure_At_Width (Lbl, Get_Geometry (Lbl).Width).Height;
      begin
         Put_Line ("  label  : " & Pixel_Type'Image (Get_Geometry (Lbl).Width)
                   & " x" & Pixel_Type'Image (Real_H));
         Put_Line ("  measured at 100: " & Pixel_Type'Image (Squeezed)
                   & "  at its own width: " & Pixel_Type'Image (At_Own_W));

         --  Asked about a column narrower than the text can occupy, the
         --  label answers with the height it will really have: the words
         --  cannot break, so the extra narrowness buys no extra lines.
         Check ("a squeezed label reports the height it will really have",
                abs (Squeezed - Real_H) < 0.5);
         Check ("which is the same answer as at its own width",
                abs (Squeezed - At_Own_W) < 0.5);
      end;
   end;

   New_Line;

   --  The width query has to be the widget's own measurement.
   --
   --  Most widgets do not answer the width query themselves: they
   --  inherit the default, which forwards to Measure_Content. That
   --  forward has to dispatch, or it answers out of the base item list
   --  for widgets that deliberately measure differently. An image is the
   --  clearest case: Adi.Widget.Image reports no size of its own,
   --  because an image is scaled by the layout, while the item list
   --  carries the bitmap's pixel dimensions.
   Put_Line ("=== the width query dispatches to the widget's measurement ===");
   declare
      Pic : constant Adi.Widget.Image.Image_Handle :=
        Adi.Widget.Image.Create_Handle;
      PicW : constant Widget_Handle :=
        Adi.Widget.Image.To_Widget_Handle (Pic);
      Tall : Adi.Image.Image_Owner :=
        Adi.Image.Load_SVG_Path
          (Path_Data => "M0 0h20v600h-20z",
           Size      => (Width => 200.0, Height => 600.0),
           Fill      => (R => 255, G => 255, B => 255, A => 255));
      Loaded : constant Boolean :=
        Adi.Image.Is_Owned (Tall);
      Unconstrained, At_Width : Pixel_Type;
   begin
      Check ("the fixture image loaded", Loaded);

      if Loaded then
         Adi.Widget.Image.Set_Image (Pic, Adi.Image.To_Handle (Tall));

         --  The item that carries the bitmap only exists once the widget
         --  has been built, which is what a rendered frame does.
         --  Measuring before that would find an empty item list and
         --  agree by accident.
         Set_Geometry (PicW, (0.0, 0.0, 100.0, 40.0));
         Layout_Tree (PicW);
         Rebuild_All_Items (PicW);
         Put_Line ("  items on the image widget:"
                   & Natural'Image (Item_Count (PicW)));

         Unconstrained := Get_Preferred_Size (PicW).Height;
         At_Width := Measure_At_Width (PicW, 100.0).Height;

         Put_Line ("  image preferred h=" & Pixel_Type'Image (Unconstrained)
                   & "  at width 100 h=" & Pixel_Type'Image (At_Width));

         Check ("the image widget has an item carrying the bitmap",
                Item_Count (PicW) > 0);
         Check ("an image reports no height of its own",
                Unconstrained = 0.0);
         Check ("and answers the width query the same way, not with the "
                & "bitmap's pixel height",
                At_Width = Unconstrained);

         --  Released with the widget still holding a view of it: the
         --  view goes stale rather than dangling, so nothing has to be
         --  detached first.
         Adi.Image.Release (Tall);
      end if;
   end;

   New_Line;

   --  A grid of fixed height, each cell a column card holding scalable content that grows and a caption that does not: the grid sizes rows by asking each child's height at the cell width, so a card answering with its image's pixel height drags the row -- and the whole grid -- to the bitmap's size.
   Put_Line ("=== a card of scalable content stays in its grid cell ===");
   declare
      Grid : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Card : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Pic  : constant Adi.Widget.Image.Image_Handle :=
        Adi.Widget.Image.Create_Handle;
      Cap  : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("caption");

      Tall : Adi.Image.Image_Owner :=
        Adi.Image.Load_SVG_Path
          (Path_Data => "M0 0h20v600h-20z",
           Size      => (Width => 200.0, Height => 600.0),
           Fill      => (R => 255, G => 255, B => 255, A => 255));
      Loaded : constant Boolean :=
        Adi.Image.Is_Owned (Tall);

      Grid_H : constant Pixel_Type := 150.0;
      Grid_Rules : constant Style_Rules :=
        (Display               => Set (Adi.CSS_Styles.Grid),
         Grid_Columns          => Set (Grid_Columns_Value (2)),
         Gap                   => Set (Gap (Px (8.0))),
         Height                => Set (Size (Px (Float (Grid_H)))),
         others                => <>);
      Card_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Column),
         Gap            => Set (Gap (Px (8.0))),
         Padding        => Set (CSS_Box (Px (8), Px (8), Px (8), Px (8))),
         others         => <>);
      --  Scalable: takes what is left, demands nothing.
      Pic_Rules : constant Style_Rules :=
        (Flex_Grow => Set (1.0), others => <>);
      --  The caption keeps its height whatever happens to the card.
      Cap_Rules : constant Style_Rules :=
        (Flex_Shrink => Set (0.0), others => <>);
      function Contains (Outer, Inner : Rectangle) return Boolean is
        (Inner.Y >= Outer.Y - 0.5
         and then Inner.Y + Inner.Height <= Outer.Y + Outer.Height + 0.5);
   begin
      Check ("the fixture image loaded", Loaded);

      if Loaded then
         Adi.Widget.Image.Set_Image (Pic, Adi.Image.To_Handle (Tall));

         Set_Part_Style (+Grid, Main_Part, From (Grid_Rules).Build);
         Set_Part_Style (+Card, Main_Part, From (Card_Rules).Build);
         Set_Part_Style (Adi.Widget.Image.To_Widget_Handle (Pic), Main_Part,
                         From (Pic_Rules).Build);
         Set_Part_Style (+Cap, Main_Part, From (Cap_Rules).Build);

         Add_Child (+Card, Adi.Widget.Image.To_Widget_Handle (Pic));
         Add_Child (+Card, +Cap);
         Add_Child (+Grid, +Card);

         Set_Geometry (+Grid, (0.0, 0.0, 400.0, Grid_H));

         --  Two frames: the first lays out and builds the items, the
         --  second lays out again with those items in place. The grid
         --  measures its cells on every pass, so the second one is where
         --  a measurement taken off the bitmap would reach the row
         --  heights.
         Layout_Tree (+Grid);
         Rebuild_All_Items (+Grid);
         Mark_Dirty (+Grid);
         Layout_Tree (+Grid);

         declare
            --  The box the grid was given, not the one it ended up with.
            Given : constant Rectangle := (0.0, 0.0, 400.0, Grid_H);
            Grid_G : constant Rectangle := Get_Geometry (+Grid);
            Card_G : constant Rectangle := Get_Geometry (+Card);
            Cap_G  : constant Rectangle := Get_Geometry (+Cap);
         begin
            Put_Line ("  grid  y=" & Pixel_Type'Image (Grid_G.Y)
                      & " h=" & Pixel_Type'Image (Grid_G.Height)
                      & "   card y=" & Pixel_Type'Image (Card_G.Y)
                      & " h=" & Pixel_Type'Image (Card_G.Height)
                      & "   caption y=" & Pixel_Type'Image (Cap_G.Y)
                      & " h=" & Pixel_Type'Image (Cap_G.Height));

            Check ("the card stays within the height the grid was given",
                   Contains (Given, Card_G));
            Check ("the caption stays inside the card",
                   Contains (Card_G, Cap_G));
            --  The one that was visible: the caption ended up hundreds
            --  of pixels below the grid, where nothing is drawn.
            Check ("so the caption is still on screen",
                   Contains (Given, Cap_G));
            Check ("and the grid keeps the height it was set",
                   abs (Grid_G.Height - Grid_H) < 0.5);
         end;

         --  Drop the item's reference to the bitmap before releasing it.
         Adi.Widget.Image.Set_Image (Pic, Adi.Image.Null_Image_Handle);
         Rebuild_All_Items (+Grid);
         Adi.Image.Release (Tall);
      end if;
   end;

   New_Line;

   --  text-align shifts the text block inside a slot wider than itself.
   --  The label is given a declared width and no padding, so the slack is
   --  all in one place and the offset is the whole of the alignment.
   Put_Line ("=== text-align moves the text within its slot ===");
   New_Line;
   declare
      Slot_Width : constant Pixel_Type := 200.0;

      function Offset_With (Align : Text_Align_Value;
                            Wrap  : Text_Wrap_Mode_Value := TWM_Nowrap)
                            return Pixel_Type
      is
         L : constant Widget_Handle :=
           +Adi.Widget.Label.Create_Handle ("hi");
         Main_Rules : constant Style_Rules :=
           (Width => Set (Size (Px (Float (Slot_Width)))), others => <>);
         Lbl_Rules  : constant Style_Rules :=
           (Text_Align     => Set (Align),
            Text_Wrap_Mode => Set (Wrap),
            Font_Size      => Set_Font (Px (20)),
            others         => <>);
      begin
         Set_Part_Styles
           (L, [Main_Part  => (Style   => From (Main_Rules).Build,
                               Enabled => True),
                Label_Part => (Style   => From (Lbl_Rules).Build,
                               Enabled => True),
                others     => <>]);
         Set_Geometry
           (L, (X => 0.0, Y => 0.0, Width => Slot_Width, Height => 40.0));
         Layout (L);
         Build_Items (L);

         declare
            Items : constant Items_List.Vector :=
              Get_Items_For_Part (L, Label_Part);
         begin
            if Items.Is_Empty then
               return -1.0;
            end if;
            return Items.First_Element.Text_Offset_X;
         end;
      end Offset_With;

      Left_Off   : constant Pixel_Type := Offset_With (Text_Left);
      Center_Off : constant Pixel_Type := Offset_With (Text_Center);
      Right_Off  : constant Pixel_Type := Offset_With (Text_Right);
      Wrapped    : constant Pixel_Type :=
        Offset_With (Text_Center, TWM_Wrap);
   begin
      Put_Line ("  left=" & Pixel_Type'Image (Left_Off)
                & "  center=" & Pixel_Type'Image (Center_Off)
                & "  right=" & Pixel_Type'Image (Right_Off)
                & "  wrapped-center=" & Pixel_Type'Image (Wrapped));

      Check ("left alignment leaves the text at the slot's edge",
             abs (Left_Off) < 0.001);
      Check ("centring puts half the spare room before the text",
             Center_Off > 0.0
               and then abs (Center_Off - Right_Off / 2.0) < 0.001);
      Check ("right alignment spends all of it",
             Right_Off > Center_Off);
      Check ("right alignment stays inside the slot",
             Right_Off < Slot_Width);
      --  Wrapping text is aligned by SDL within its wrap width instead,
      --  so this path yields to it rather than offsetting the block.
      Check ("wrapped text is left alone", abs (Wrapped) < 0.001);
   end;

   New_Line;

   ----------------------------------------------------------------------
   --  A wrapping label beside an icon, centred in its row: the text
   --  slot narrows to the room the icon leaves and is as tall as the
   --  lines it wraps to, so the text stays inside the padding
   ----------------------------------------------------------------------

   Put_Line ("--- wrapped text slot beside an icon ---");
   declare
      Lbl : constant Widget_Handle :=
        +Adi.Widget.Label.Create_Handle ("Save Document");
      Main_Rules : constant Style_Rules :=
        (Display        => Set (Flex),
         Flex_Direction => Set (Row),
         Align_Items    => Set (Center),
         Gap            => Set (Gap (Px (8.0))),
         Padding        => Set (CSS_Box (Px (10.0), Px (10.0),
                                         Px (10.0), Px (10.0))),
         others         => <>);
      Icon_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (24.0))),
         Height => Set (Size (Px (24.0))),
         others => <>);
      Text_Rules : constant Style_Rules :=
        (Font_Size => Set_Font (Px (16.0)), others => <>);
      One_Line_H, Width, Height : Pixel_Type;
      Slot : Rectangle;
   begin
      Set_Part_Style (Lbl, Main_Part, From (Main_Rules).Build);
      Set_Part_Style (Lbl, Icon_Part, From (Icon_Rules).Build);
      Set_Part_Style (Lbl, Label_Part, From (Text_Rules).Build);
      Adi.Widget.Label.Set_Icon
        (Adi.Widget.Label.Try_As_Label (Lbl),
         Test_Support.Keep (Adi.Image.Create_Empty));

      One_Line_H := Get_Preferred_Size (Lbl).Height;
      --  label_example's width when narrowed: room for the icon, the
      --  gap and the widest word, not the phrase
      Width  := 134.0;
      Height := Measure_At_Width (Lbl, Width).Height;
      Set_Geometry (Lbl, (0.0, 0.0, Width, Height));
      Layout (Lbl);
      Update (Lbl);
      Slot := Get_Items_For_Part (Lbl, Label_Part).First_Element.Geometry;

      Put_Line ("  label" & Pixel_Type'Image (Width) & " x"
                & Pixel_Type'Image (Height) & ", one line"
                & Pixel_Type'Image (One_Line_H) & ", text slot y"
                & Pixel_Type'Image (Slot.Y) & " h"
                & Pixel_Type'Image (Slot.Height) & " w"
                & Pixel_Type'Image (Slot.Width));

      Check ("the text wraps at this width", Height > One_Line_H);
      Check ("the slot is as tall as the wrapped lines",
             Slot.Height = Height - 20.0);
      Check ("the slot starts at the top padding", Slot.Y = 10.0);
      Check ("the slot ends inside the bottom padding",
             Slot.Y + Slot.Height <= Height - 10.0);
      Check ("the slot is no wider than the room beside the icon",
             Slot.Width <= Width - 20.0 - 24.0 - 8.0 + 0.001);
   end;

   New_Line;

   Put_Line ("--- a column child that is not stretched wraps ---");
   declare
      procedure Check_Wraps (Name : String; Box, Kid : Style_Rules) is
         Column_Box : Widget_Handle := +Adi.Widget.Box.Create_Handle;
         Lbl : constant Widget_Handle :=
           +Adi.Widget.Label.Create_Handle ("aaaa bbbb cccc dddd eeee");
         G : Rectangle;
      begin
         Set_Part_Style (Column_Box, Main_Part, From
           ((Box with delta Display => Set (Flex), Flex_Direction => Set (Column))).Build);
         Set_Part_Style (Lbl, Main_Part, From
           ((Kid with delta Text_Wrap_Mode => Set (TWM_Wrap),
                            Font_Size      => Set_Font (Px (20)))).Build);
         Add_Child (Column_Box, Lbl);
         Set_Geometry (Column_Box, (0.0, 0.0, 100.0, 200.0));
         Layout (Column_Box);
         G := Get_Geometry (Lbl);
         Check (Name & G'Image,
                G.X >= 0.0 and then G.X + G.Width <= 100.0
                and then G.Height = Measure_At_Width (Lbl, G.Width).Height
                and then G.Height > Get_Preferred_Size (Lbl).Height);
         Destroy (Column_Box);
      end Check_Wraps;
   begin
      Check_Wraps
        ("margin: 0 auto", (others => <>),
         (Margin => Set_Margin (Zero_Margin, Auto_Margin, Zero_Margin, Auto_Margin),
          others => <>));
      Check_Wraps
        ("align-items: center", (Align_Items => Set (Center), others => <>), (others => <>));
   end;

   New_Line;

   Test_Support.Finish;
end Label_Wrap_Test;
