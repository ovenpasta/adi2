--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutovg, Copyright (c) 2020-2025 Samuel Ugochukwu (MIT).

pragma Ada_2022;

private with Adi.VG.Buffers;

--  A path of lines and cubic curves; quadratics and arcs are added as
--  cubics. Reset keeps the storage, so one path serves many shapes; its
--  owner frees it.
package Adi.VG.Paths with SPARK_Mode, Always_Terminates is

   type Command is (Move_To, Line_To, Cubic_To, Close);

   type Path is limited private;

   function Is_Empty (P : Path) return Boolean;
   procedure Reset (P : in out Path)
     with Post => Is_Empty (P);
   procedure Free (P : in out Path)
     with Post => Is_Empty (P) and then Is_Free (P);

   --  P holds no storage.
   function Is_Free (P : Path) return Boolean with Ghost;

   procedure Move_To (P : in out Path; X, Y : Coordinate);
   procedure Line_To (P : in out Path; X, Y : Coordinate);
   procedure Quad_To (P : in out Path; X1, Y1, X2, Y2 : Coordinate);
   procedure Cubic_To (P : in out Path; X1, Y1, X2, Y2, X3, Y3 : Coordinate);
   --  SVG's elliptical arc (SVG 2 9.5.1), Angle in radians.
   procedure Arc_To
     (P                : in out Path;
      RX, RY, Angle    : Coordinate;
      Large_Arc, Sweep : Boolean;
      X, Y             : Coordinate);
   procedure Close (P : in out Path);

   procedure Add_Rect (P : in out Path; R : Rect);
   procedure Add_Round_Rect (P : in out Path; R : Rect; RX, RY : Coordinate);
   procedure Add_Ellipse (P : in out Path; CX, CY, RX, RY : Coordinate);
   procedure Add_Path (P : in out Path; Source : Path; M : Matrix := Identity);

   --  SVG path data (SVG 2 9.3) appended to P: Whole is False at the first
   --  error, what comes before it kept, as SVG draws it.
   procedure Parse (P : in out Path; Data : String; Whole : out Boolean)
     with Pre => Data'First >= 1 and then Data'Last < Positive'Last;

   ---------------------------------------------------------------------
   --  Reading
   ---------------------------------------------------------------------

   --  A command's points: 1 .. 3 for Cubic_To, 1 for the others, that of
   --  Close being the one it returns to.
   type Point_Array is array (Positive range <>) of Point;

   subtype Element_Points is Point_Array (1 .. 3);

   type Cursor is private;

   function First (P : Path) return Cursor;
   function Has_Element (P : Path; C : Cursor) return Boolean;
   --  How many more elements there may be: Next takes one.
   function Remaining (P : Path; C : Cursor) return Natural;
   --  The element at C, and C moved past it.
   procedure Next
     (P      : Path;
      C      : in out Cursor;
      Kind   : out Command;
      Points : out Element_Points)
     with Pre  => Has_Element (P, C),
          Post => Remaining (P, C) < Remaining (P, C'Old);

   function Point_Count (P : Path) return Natural;
   function Contour_Count (P : Path) return Natural;

   --  The bounds of P mapped by M, those of the curves, not of their
   --  control points; Invalid_Rect for an empty path.
   function Extents (P : Path; M : Matrix := Identity) return Rect;

   ---------------------------------------------------------------------
   --  Derived paths, appended to Result
   ---------------------------------------------------------------------

   --  P with its curves as lines, about Tolerance of a unit away at most.
   --  For pixels, a quarter over the scale to them.
   procedure Flatten
     (P : Path; Result : in out Path; Tolerance : Length := 0.25);

   --  Dashes and gaps one path is cut into: past it the rest is one.
   Max_Dashes : constant := 1_000_000;

   --  P's dashes, flattened; P itself when Dashes sum to nothing.
   procedure Dash
     (P         : Path;
      Offset    : Coordinate;
      Dashes    : Dash_Array;
      Result    : in out Path;
      Tolerance : Length := 0.25)
     with Pre => Dashes'First = 1 and then Dashes'Last in 0 .. Dash_Number'Last;

private

   package Point_Buffers is new Buffers (Point, (0.0, 0.0));
   package Command_Buffers is new Buffers (Command, Close);

   type Path is limited record
      Commands  : Command_Buffers.Buffer;
      Points    : Point_Buffers.Buffer;
      Start     : Point;
      Contours  : Command_Buffers.Size := 0;
      Has_Curve : Boolean := False;
   end record;

   function Is_Empty (P : Path) return Boolean is (P.Commands.Count = 0);
   use type Command_Buffers.Elements_Access;
   use type Point_Buffers.Elements_Access;
   function Is_Free (P : Path) return Boolean is
     (P.Commands.Data = null and then P.Points.Data = null);
   function Point_Count (P : Path) return Natural is (P.Points.Count);
   function Contour_Count (P : Path) return Natural is (P.Contours);

   type Cursor is record
      Command, Point : Positive := 1;
   end record;

   function First (P : Path) return Cursor is (Command => 1, Point => 1);

   --  Both lists are looked at: a path too long to hold lacks points.
   function Has_Element (P : Path; C : Cursor) return Boolean is
     (C.Command <= P.Commands.Count
      and then C.Point <= P.Points.Count
      and then (P.Commands.Data (C.Command) /= Cubic_To
                or else C.Point <= P.Points.Count - 2));

   function Remaining (P : Path; C : Cursor) return Natural is
     (Integer'Max (0, P.Commands.Count - (C.Command - 1)));

end Adi.VG.Paths;
