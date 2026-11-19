--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.HTML_Floats is

   procedure Reset (Area : out Float_Area) is
   begin
      Area := (others => <>);
   end Reset;

   function Is_Empty (Area : Float_Area) return Boolean is (Area.Floats.Is_Empty);

   --  Edges this close are taken as touching: rounding must not make a
   --  line that ends at a float's bottom meet it.
   Slack : constant Pixel_Type := 0.01;

   --  The restricted bodies below name Left and Right by these, as an
   --  overloaded literal counts as a call against Local_Restrictions,
   --  and walk the floats by index: a container's iterator is returned
   --  on the secondary stack, which Local_Restrictions does not check
   --  in the predefined library.
   Float_Left   : constant Float_Side := Left;
   Float_Right  : constant Float_Side := Right;
   Clears_Left  : constant Clear_Side := Left;
   Clears_Right : constant Clear_Side := Right;

   function Overlaps (F : Placed; Y, Height : Pixel_Type) return Boolean
     with Local_Restrictions => (No_Secondary_Stack);

   function Overlaps (F : Placed; Y, Height : Pixel_Type) return Boolean is
     (F.Box.Y < Y + Pixel_Type'Max (Height, Slack) - Slack
      and then Y < F.Box.Y + F.Box.Height - Slack);

   procedure Free_Range
     (Area        : Float_Area;
      Y, Height   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Start, Stop : out Pixel_Type) is
   begin
      Start := Left_Edge;
      Stop := Right_Edge;
      for I in 1 .. Area.Floats.Last_Index loop
         declare
            F : constant Placed := Area.Floats.Element (I);
         begin
            if Overlaps (F, Y, Height) then
               case F.Side is
                  when Float_Left  => Start := Pixel_Type'Max (Start, F.Box.X + F.Box.Width);
                  when Float_Right => Stop := Pixel_Type'Min (Stop, F.Box.X);
               end case;
            end if;
         end;
      end loop;
   end Free_Range;

   --  The lowest bottom, below Y, of the floats overlapping Y .. Y +
   --  Height: where the room there next changes. Y itself when none.
   function Next_Change (Area : Float_Area; Y, Height : Pixel_Type) return Pixel_Type
     with Local_Restrictions => (No_Secondary_Stack);

   function Next_Change (Area : Float_Area; Y, Height : Pixel_Type) return Pixel_Type is
      Next : Pixel_Type := Pixel_Type'Last;
   begin
      for I in 1 .. Area.Floats.Last_Index loop
         declare
            F : constant Placed := Area.Floats.Element (I);
         begin
            if Overlaps (F, Y, Height) and then F.Box.Y + F.Box.Height > Y then
               Next := Pixel_Type'Min (Next, F.Box.Y + F.Box.Height);
            end if;
         end;
      end loop;
      return (if Next = Pixel_Type'Last then Y else Next);
   end Next_Change;

   procedure Fit
     (Area        : Float_Area;
      Width       : Pixel_Type;
      Height      : Pixel_Type;
      Top         : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type;
      Y           : out Pixel_Type;
      Start, Stop : out Pixel_Type) is
   begin
      Y := Top;
      loop
         Free_Range (Area, Y, Height, Left_Edge, Right_Edge, Start, Stop);
         exit when Stop - Start >= Width;
         declare
            Next : constant Pixel_Type := Next_Change (Area, Y, Height);
         begin
            --  No float narrows it here: it is wider than the context,
            --  and goes at its edge.
            exit when Next <= Y;
            Y := Next;
         end;
      end loop;
   end Fit;

   function Place
     (Area                  : in out Float_Area;
      Side                  : Float_Side;
      Width                 : Pixel_Type;
      Height                : Pixel_Type;
      Top                   : Pixel_Type;
      Left_Edge, Right_Edge : Pixel_Type) return Rectangle
   is
      W : constant Pixel_Type := Pixel_Type'Max (0.0, Width);
      H : constant Pixel_Type := Pixel_Type'Max (0.0, Height);
      Y           : Pixel_Type;
      Start, Stop : Pixel_Type;
      Box         : Rectangle;
   begin
      Fit (Area, W, H, Pixel_Type'Max (Top, Area.Last_Top),
           Left_Edge, Pixel_Type'Max (Left_Edge, Right_Edge), Y, Start, Stop);
      Box := (X      => (case Side is
                            when Float_Left  => Start,
                            when Float_Right => Stop - W),
              Y      => Y,
              Width  => W,
              Height => H);
      Area.Floats.Append (Placed'(Side => Side, Box => Box));
      Area.Last_Top := Y;
      return Box;
   end Place;

   function Clear_Y (Area : Float_Area; Side : Clear_Side; Top : Pixel_Type) return Pixel_Type is
      Y : Pixel_Type := Top;
   begin
      if Side = None then
         return Top;
      end if;
      for I in 1 .. Area.Floats.Last_Index loop
         declare
            F : constant Placed := Area.Floats.Element (I);
         begin
            if Side = Both
              or else (Side = Clears_Left and then F.Side = Float_Left)
              or else (Side = Clears_Right and then F.Side = Float_Right)
            then
               Y := Pixel_Type'Max (Y, F.Box.Y + F.Box.Height);
            end if;
         end;
      end loop;
      return Y;
   end Clear_Y;

   function Bottom (Area : Float_Area; Top : Pixel_Type := 0.0) return Pixel_Type is
     (Clear_Y (Area, Both, Top));

end Adi.HTML_Floats;
