pragma Ada_2022;

with Adi.Core;              use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Widget;            use Adi.Widget;
with Adi.Widget.Button.Switch;
with Adi.Widget_Styles;     use Adi.Widget_Styles;
with Test_Support;          use Test_Support;

--  A switch measures from its ::knob part: two knobs wide and one high,
--  plus the knob's margins and the track's padding and border.  An axis
--  the knob leaves unsized measures zero.
procedure Switch_Measure_Test is

   function New_Switch return Widget_Handle is
     (Adi.Widget.Button.Switch."+" (Adi.Widget.Button.Switch.Create_Handle));

   function Image (S : Size_2D) return String is
     ("(" & S.Width'Image & "," & S.Height'Image & " )");

   Knob_Margin : constant Opt_Margin_Sides :=
     Set_Margin (Top    => Margin (Px (2.0)),
                 Right  => Margin (Px (3.0)),
                 Bottom => Margin (Px (4.0)),
                 Left   => Margin (Px (5.0)));

   Track_Rules : constant Style_Rules :=
     (Padding => Set (CSS_Box (Px (1.0))), others => <>);

   procedure Test_Sized_Knob is
      H : Widget_Handle := New_Switch;
      Knob_Rules : constant Style_Rules :=
        (Width  => Set (Size (Px (20.0))),
         Height => Set (Size (Px (20.0))),
         Margin => Knob_Margin,
         others => <>);
      Expected : constant Size_2D :=
        (Width  => 2.0 * 20.0 + 3.0 + 5.0 + 2.0 * 1.0,
         Height => 20.0 + 2.0 + 4.0 + 2.0 * 1.0);
   begin
      Section ("A knob 20px square with margins");
      Set_Part_Style (H, Main_Part, From (Track_Rules).Build);
      Set_Part_Style (H, Knob_Part, From (Knob_Rules).Build);

      Assert (Measure_Content (H) = Expected,
              "measures two knobs wide and one high, with margins and"
              & " padding: got " & Image (Measure_Content (H)));
      Assert (Get_Preferred_Size (H) = Expected,
              "and prefers that size when the switch sets none");
      Destroy (H);
   end Test_Sized_Knob;

   procedure Test_Unsized_Knob is
      H : Widget_Handle := New_Switch;
   begin
      Section ("A knob with no size");
      Assert (Measure_Content (H) = (0.0, 0.0),
              "an unstyled switch measures nothing: got "
              & Image (Measure_Content (H)));

      Set_Part_Style (H, Main_Part, From (Track_Rules).Build);
      Set_Part_Style
        (H, Knob_Part,
         From (Style_Rules'(Margin => Knob_Margin, others => <>)).Build);
      Assert (Measure_Content (H) = (0.0, 0.0),
              "margins and padding alone add nothing: got "
              & Image (Measure_Content (H)));
      Destroy (H);
   end Test_Unsized_Knob;

   procedure Test_One_Axis is
      H : Widget_Handle := New_Switch;
      W : Widget_Handle := New_Switch;
      Height_Only : constant Style_Rules :=
        (Height => Set (Size (Px (20.0))),
         Margin => Knob_Margin,
         others => <>);
      Width_Only : constant Style_Rules :=
        (Width  => Set (Size (Px (20.0))),
         Margin => Knob_Margin,
         others => <>);
   begin
      Section ("A knob sized on one axis");
      Set_Part_Style (H, Main_Part, From (Track_Rules).Build);
      Set_Part_Style (H, Knob_Part, From (Height_Only).Build);
      Assert (Measure_Content (H)
                = (2.0 * 20.0 + 3.0 + 5.0 + 2.0, 20.0 + 2.0 + 4.0 + 2.0),
              "an unsized knob width follows its height, as it is drawn:"
              & " got " & Image (Measure_Content (H)));

      Set_Part_Style (W, Main_Part, From (Track_Rules).Build);
      Set_Part_Style (W, Knob_Part, From (Width_Only).Build);
      Assert (Measure_Content (W) = (2.0 * 20.0 + 3.0 + 5.0 + 2.0, 0.0),
              "an unsized knob height fills the track, so the height is"
              & " left to layout: got " & Image (Measure_Content (W)));
      Destroy (H);
      Destroy (W);
   end Test_One_Axis;

   procedure Test_Percent_Knob is
      H : Widget_Handle := New_Switch;
      Knob_Rules : constant Style_Rules :=
        (Width  => Set (Size (Pct (40.0))),
         Height => Set (Size (Px (20.0))),
         others => <>);
      Mixed : Length_Value;
   begin
      Section ("A knob sized in percent of the track");
      Set_Part_Style (H, Knob_Part, From (Knob_Rules).Build);
      Assert (Measure_Content (H) = (0.0, 20.0),
              "a percentage cannot size the track it is taken of: got "
              & Image (Measure_Content (H)));

      Assert (Adi.CSS_Calc.Parse ("calc(40% + 4px)", Mixed), "calc parses");
      Set_Part_Style
        (H, Knob_Part,
         From (Style_Rules'(Width  => Set (Size (Mixed)),
                            Height => Set (Size (Px (20.0))),
                            others => <>)).Build);
      Assert (Measure_Content (H) = (0.0, 20.0),
              "nor can a calc() holding one: got "
              & Image (Measure_Content (H)));
      Destroy (H);
   end Test_Percent_Knob;

begin
   Start_Suite ("Switch Measure Test");

   Test_Sized_Knob;
   Test_Unsized_Knob;
   Test_One_Axis;
   Test_Percent_Knob;
   Pump_Widget_Store;

   Finish;
end Switch_Measure_Test;
