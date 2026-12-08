pragma Ada_2022;

with Adi.Image;

package Test_Support is

   --  Print the suite header line. Html views made after it raise when
   --  their document fails (Adi.Widget.Html_View.Propagate).
   procedure Start_Suite (Name : String);

   --  Print a section marker ("-- Name --").
   procedure Section (Name : String);

   --  Count and report one check. Failures print "[FAIL] Message";
   --  passes count silently (matching the majority of existing tests).
   procedure Assert (Condition : Boolean; Message : String);

   --  Print the summary line and set a failing process exit status
   --  when any Assert failed. Call as the last statement of a test.
   procedure Finish;

   function Failures return Natural;

   --  The wall-clock bound a check with no work count to read keeps: it
   --  catches a hang or a cost grown by orders of magnitude (a quadratic
   --  walk over a large input), not a slowdown. Not a performance bound.
   --  The slowest such check, html_view_work_test's 50,000 leveled
   --  siblings, takes 2.1 s on a quiet development machine and 5 to 6 s
   --  under load; the glued content there 1.1 s and 3 s; the rest, in
   --  html_view_svg_test, html_view_test, html_view_svg_paint_test,
   --  html_view_rtl_test and bidi_test, under 0.4 s quiet.
   Hang_Guard : constant Duration := 60.0;

   --  Keep an image for the rest of the program and hand back a view of
   --  it. A test draws through views, and something has to own; where
   --  what is under test is the owning itself, hold the owner instead.
   function Keep (O : Adi.Image.Image_Owner) return Adi.Image.Image_Handle;

end Test_Support;
