--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Strings.Unbounded;
private with Ada.Containers.Vectors;

--  grid-template-areas: the value a sheet writes, the normal form a style
--  keeps, and the map a grid lays its items out by.
--
--  The normal form is the rows joined by '/', each row its cell names
--  joined by single spaces, a null cell written '.': the value
--  'a a' '. b' is "a a/. b". A template is valid when every row has as
--  many cells, there are at most Max_Columns of them and Max_Rows rows,
--  no name is longer than Adi.Grid_Lines.Max_Name_Length, and each
--  name's cells make one filled rectangle.
package Adi.Grid_Areas is

   Max_Columns : constant := 16;
   Max_Rows    : constant := 32;

   --  Value as a sheet writes it, one quoted string per row, in its
   --  normal form; "" for a value that is not a valid template. "none"
   --  is not read here.
   function Normal_Form (Value : String) return String;

   --  Whether Normal is a template in the normal form.
   function Is_Normal (Normal : String) return Boolean;

   type Area_Map is private;

   No_Areas : constant Area_Map;

   --  The map of a template in the normal form; No_Areas for "" or for
   --  text that is not one.
   function Read (Normal : String) return Area_Map;

   function Rows (Map : Area_Map) return Natural;
   function Columns (Map : Area_Map) return Natural;

   --  The area named Name, its first row and column and how many of each
   --  it spans; False when the map names no such area.
   function Find
     (Map         : Area_Map;
      Name        : String;
      Row, Column : out Positive;
      Row_Span    : out Positive;
      Column_Span : out Positive) return Boolean;

private

   use Ada.Strings.Unbounded;

   type Area is record
      Name                : Unbounded_String;
      Row, Column         : Positive := 1;
      Last_Row, Last_Col  : Positive := 1;
   end record;

   package Area_Vectors is new Ada.Containers.Vectors (Positive, Area);

   type Area_Map is record
      Row_Count, Column_Count : Natural := 0;
      Areas                   : Area_Vectors.Vector;
   end record;

   No_Areas : constant Area_Map := (others => <>);

end Adi.Grid_Areas;
