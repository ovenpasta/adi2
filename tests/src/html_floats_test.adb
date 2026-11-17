pragma Ada_2022;

with Adi.Core;        use Adi.Core;
with Adi.HTML_Floats; use Adi.HTML_Floats;
with Test_Support;    use Test_Support;

--  Floats in one context 600 wide: where they go, and the room they
--  leave lines and blocks beside them.
procedure Html_Floats_Test is

   function Near (A, B : Pixel_Type) return Boolean is (abs (A - B) < 0.01);

   procedure Box_Is (Got : Rectangle; X, Y, W, H : Pixel_Type; What : String) is
   begin
      Assert (Near (Got.X, X) and then Near (Got.Y, Y)
              and then Near (Got.Width, W) and then Near (Got.Height, H),
              What & ": got" & Got.X'Image & Got.Y'Image & Got.Width'Image & Got.Height'Image);
   end Box_Is;

   procedure Room_Is
     (Area : Float_Area; Y, H : Pixel_Type; Start, Stop : Pixel_Type; What : String)
   is
      S, E : Pixel_Type;
   begin
      Free_Range (Area, Y, H, 0.0, 600.0, S, E);
      Assert (Near (S, Start) and then Near (E, Stop), What & ": got" & S'Image & E'Image);
   end Room_Is;

   Area : Float_Area;
begin
   Start_Suite ("HTML Floats Test");

   Section ("no floats");
   Reset (Area);
   Assert (Is_Empty (Area), "a new area holds no floats");
   Room_Is (Area, 0.0, 16.0, 0.0, 600.0, "a line has the whole width");
   Assert (Near (Bottom (Area, 12.0), 12.0), "the bottom of none is the top given");
   Assert (Near (Clear_Y (Area, Both, 5.0), 5.0), "clearing nothing moves nothing");

   Section ("a float and the lines beside it");
   Box_Is (Place (Area, Left, 100.0, 50.0, 0.0, 0.0, 600.0), 0.0, 0.0, 100.0, 50.0, "a left float at the left edge");
   Room_Is (Area, 10.0, 16.0, 100.0, 600.0, "a line beside it starts after it");
   Room_Is (Area, 45.0, 16.0, 100.0, 600.0, "a line reaching past its bottom still meets it");
   Room_Is (Area, 50.0, 16.0, 0.0, 600.0, "a line below it has the whole width");

   Section ("floats on both sides, and stacking");
   Box_Is (Place (Area, Right, 200.0, 30.0, 0.0, 0.0, 600.0), 400.0, 0.0, 200.0, 30.0, "a right float at the right edge");
   Room_Is (Area, 10.0, 16.0, 100.0, 400.0, "a line between them");
   Box_Is (Place (Area, Left, 100.0, 20.0, 0.0, 0.0, 600.0), 100.0, 0.0, 100.0, 20.0,
           "a second left float beside the first");
   Room_Is (Area, 5.0, 10.0, 200.0, 400.0, "the line narrows to what both leave");

   Section ("a float too wide for the room moves down");
   --  At 0 only 200 is free, at 20 300, at 30 500.
   Box_Is (Place (Area, Left, 350.0, 10.0, 0.0, 0.0, 600.0), 100.0, 30.0, 350.0, 10.0,
           "it goes where it first fits");
   Box_Is (Place (Area, Right, 50.0, 10.0, 0.0, 0.0, 600.0), 550.0, 30.0, 50.0, 10.0,
           "and a later float goes no higher than it");

   Section ("clear");
   Assert (Near (Clear_Y (Area, Left, 0.0), 50.0), "clear left is below the lowest left float");
   Assert (Near (Clear_Y (Area, Right, 0.0), 40.0), "clear right is below the lowest right float");
   Assert (Near (Clear_Y (Area, Both, 0.0), 50.0), "clear both is below them all");
   Assert (Near (Clear_Y (Area, Both, 70.0), 70.0), "content already below stays");
   Assert (Near (Bottom (Area), 50.0), "the bottom is the lowest float's");

   Section ("a box that may not overlap floats");
   declare
      Y, S, E : Pixel_Type;
   begin
      --  40 high, it meets the floats at 30 too: the first room is at 40.
      Fit (Area, 250.0, 40.0, 0.0, 0.0, 600.0, Y, S, E);
      Assert (Near (Y, 40.0) and then Near (S, 100.0),
              "it goes beside them where it fits:" & Y'Image & S'Image);
      Fit (Area, 250.0, 5.0, 0.0, 0.0, 600.0, Y, S, E);
      Assert (Near (Y, 20.0) and then Near (S, 100.0) and then Near (E, 400.0),
              "a shorter one fits higher:" & Y'Image & S'Image);
      Fit (Area, 800.0, 40.0, 0.0, 0.0, 600.0, Y, S, E);
      Assert (Near (Y, 50.0) and then Near (S, 0.0) and then Near (E, 600.0),
              "one wider than the context goes below them all:" & Y'Image);
   end;

   Section ("a float wider than the context");
   Reset (Area);
   Box_Is (Place (Area, Left, 100.0, 20.0, 0.0, 0.0, 600.0), 0.0, 0.0, 100.0, 20.0, "a float first");
   Box_Is (Place (Area, Left, 700.0, 10.0, 0.0, 0.0, 600.0), 0.0, 20.0, 700.0, 10.0,
           "a wider one goes at the edge, below what it would meet");

   Box_Is (Place (Area, Right, 650.0, 10.0, 0.0, 0.0, 600.0), -50.0, 30.0, 650.0, 10.0,
           "a wider right float overflows the left edge");

   Section ("degenerate sizes and edges");
   Reset (Area);
   Box_Is (Place (Area, Left, 100.0, 0.0, 0.0, 0.0, 600.0), 0.0, 0.0, 100.0, 0.0, "a float of no height");
   Room_Is (Area, 0.0, 16.0, 0.0, 600.0, "narrows no line");
   Box_Is (Place (Area, Right, -20.0, 10.0, 0.0, 0.0, 600.0), 600.0, 0.0, 0.0, 10.0,
           "a negative width counts as zero");
   Box_Is (Place (Area, Left, 100.0, 30.0, 0.0, 0.0, 600.0), 0.0, 0.0, 100.0, 30.0, "a float");
   Room_Is (Area, 30.0 - 0.001, 16.0, 0.0, 600.0, "a line ending at its bottom, give or take rounding, is clear");
   Assert (Near (Clear_Y (Area, None, 3.0), 3.0), "clear: none moves nothing");
   declare
      Y, S, E : Pixel_Type;
   begin
      Fit (Area, 50.0, 10.0, 0.0, 120.0, 300.0, Y, S, E);
      Assert (Near (Y, 0.0) and then Near (S, 120.0) and then Near (E, 300.0),
              "Fit keeps to the edges it is given");
   end;

   Section ("containing blocks");
   Reset (Area);
   Box_Is (Place (Area, Left, 50.0, 20.0, 0.0, 100.0, 300.0), 100.0, 0.0, 50.0, 20.0,
           "a float goes at its own block's edge");
   Room_Is (Area, 0.0, 10.0, 150.0, 600.0, "and narrows the lines of the whole context");
   Reset (Area);
   Box_Is (Place (Area, Right, 10.0, 10.0, 0.0, 50.0, 20.0), 40.0, 0.0, 10.0, 10.0,
           "a right edge left of the left one is the left one");

   Finish;
end Html_Floats_Test;
