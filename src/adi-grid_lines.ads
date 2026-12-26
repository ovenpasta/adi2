--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Strings.Unbounded;
private with Ada.Containers.Vectors;

--  The names a grid track list gives its lines (CSS Grid 7.2.2): the
--  names a sheet writes, the normal form a style keeps, and the map a
--  grid places its items by.
--
--  The normal form is one group per named line, in ascending line
--  order, joined by '/'; a group is the line's number and then its
--  names, single-spaced, each once, in the order the list gives them:
--  [a] 1fr [b c] 2fr [a] is "1 a/2 b c/3 a".
package Adi.Grid_Lines is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  Bytes in one name.
   Max_Name_Length : constant := 64;

   --  Names one line carries.
   Max_Names_Per_Line : constant := 8;

   --  Names one track list gives its lines, each repeat() counted.
   Max_Template_Names : constant := 48;

   --  The last line a name can be given.
   Max_Named_Line : constant := 65_537;

   --  A <custom-ident> a line, or a placement, can name: an identifier
   --  of at most Max_Name_Length bytes, other than span, auto and the
   --  CSS-wide keywords. Names keep their case.
   function Is_Name (Text : String) return Boolean;

   --  A track list's names, gathered in line order.
   type Name_Builder is private;

   --  Gives Line the name Name. A line before the last one named, or a
   --  name past one of the limits, leaves B invalid.
   procedure Add (B : in out Name_Builder; Line : Positive; Name : String)
     with Pre => Is_Name (Name);

   --  Whether every name added was within the limits.
   function Valid (B : Name_Builder) return Boolean;

   --  The normal form of what B gathered; "" for no name.
   function Normal_Form (B : Name_Builder) return String
     with Pre => Valid (B);

   --  Lines by name.
   type Line_Names is private;

   No_Names : constant Line_Names;

   --  The map of a normal form; No_Names for "" or text that is not
   --  one.
   function Read (Normal : String) return Line_Names;

   --  The names of a list whose auto-repeat, its tracks First to Last,
   --  is repeated Times times: Names those outside it, by their line in
   --  the list as written, and Pattern its own, by the line in it. Of
   --  the pattern's no more than leave Max_Template_Names in all.
   function Repeated
     (Names, Pattern : Line_Names; First, Last, Times : Positive) return Line_Names
   with Pre => First <= Last;

   --  How many lines carry the name Name & Suffix.
   function Count (Map : Line_Names; Name : String; Suffix : String := "")
     return Natural;

   type Line_Array is array (1 .. Max_Template_Names) of Positive;

   --  The lines carrying it, in line order: Lines (1 .. Count).
   procedure Find
     (Map    : Line_Names;
      Name   : String;
      Suffix : String;
      Lines  : out Line_Array;
      Count  : out Natural);

private

   use Ada.Strings.Unbounded;

   type Name_Builder is record
      Text       : Unbounded_String;
      --  The line the last group names, and the names it holds.
      Line       : Natural := 0;
      Group      : Unbounded_String;
      Line_Names : Natural := 0;
      Total      : Natural := 0;
      Ok         : Boolean := True;
   end record;

   type Entry_Span is record
      Line        : Positive := 1;
      First, Last : Positive := 1;
   end record;

   package Entry_Vectors is new Ada.Containers.Vectors (Positive, Entry_Span);

   --  Each name is a span of Text, ascending by line.
   type Line_Names is record
      Text    : Unbounded_String;
      Entries : Entry_Vectors.Vector;
   end record;

   No_Names : constant Line_Names := (others => <>);

end Adi.Grid_Lines;
