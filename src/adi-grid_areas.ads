--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Strings.Unbounded;

--  grid-template-areas: the value a sheet writes, the normal form a style
--  keeps, and the map a grid lays its items out by.
--
--  The normal form is the rows joined by '/', each row its cell names
--  joined by single spaces, a null cell written '.': the value
--  'a a' '. b' is "a a/. b". A template is valid when every row has as
--  many cells, there are at most Max_Columns of them and Max_Rows rows,
--  no name is longer than Adi.Grid_Lines.Max_Name_Length, and each
--  name's cells make one filled rectangle.
package Adi.Grid_Areas with SPARK_Mode, Always_Terminates is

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
      Column_Span : out Positive) return Boolean
   with Side_Effects;

private

   use Ada.Strings.Unbounded;

   --  The template as read, its rows parted by '/', and what it counts.
   type Area_Map is record
      Text         : Unbounded_String;
      Row_Count    : Natural range 0 .. Max_Rows := 0;
      Column_Count : Natural range 0 .. Max_Columns := 0;
   end record
     with Predicate => Length (Text) < Natural'Last - 1;

   No_Areas : constant Area_Map := (others => <>);

end Adi.Grid_Areas;
