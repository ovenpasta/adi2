--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

private with Ada.Strings.Unbounded;

--  The names a grid track list gives its lines (CSS Grid 7.2.2): the
--  names a sheet writes, the normal form a style keeps, and the map a
--  grid places its items by.
--
--  The normal form is one group per named line, in ascending line
--  order, joined by '/'; a group is the line's number and then its
--  names, single-spaced, each once, in the order the list gives them:
--  [a] 1fr [b c] 2fr [a] is "1 a/2 b c/3 a".
package Adi.Grid_Lines with SPARK_Mode, Always_Terminates is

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
   function Is_Name (Text : String) return Boolean
   with Post => (if Is_Name'Result then Text'Length in 1 .. Max_Name_Length);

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
   --  the pattern's no more than leave Max_Template_Names in all. No
   --  repetition reaches past Max_Named_Line.
   function Repeated
     (Names, Pattern : Line_Names; First, Last, Times : Positive) return Line_Names
   with Pre => First <= Last and then Last <= Max_Named_Line
               and then Times <= Max_Named_Line / (Last - First + 1);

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

   --  The longest normal form: each name with the space before it, and
   --  for the group of each a '/', a line number and a space at most.
   Max_Normal_Length : constant := Max_Template_Names * (Max_Name_Length + 7);

   subtype Group_Count is Natural range 0 .. Max_Names_Per_Line + 1;
   subtype Name_Count is Natural range 0 .. Max_Template_Names + 1;

   type Name_Builder is record
      Text       : Unbounded_String;
      --  The line the last group names, and the names it holds.
      Line       : Natural := 0;
      Group      : Unbounded_String;
      Line_Names : Group_Count := 0;
      Total      : Name_Count := 0;
      Ok         : Boolean := True;
   end record
     with Predicate =>
       Line <= Max_Named_Line
       and then Line_Names <= Total
       and then (Line = 0) = (Line_Names = 0)
       and then (if Ok then
                   Line_Names <= Max_Names_Per_Line and then Total <= Max_Template_Names)
       and then (if Line_Names = 0 then Length (Group) = 0
                 else Length (Group) < Line_Names * (Max_Name_Length + 1))
       and then Length (Text) <= (Total - Line_Names) * (Max_Name_Length + 7);

   --  The longest text a map holds: that of a repetition, each name a
   --  span of two normal forms at most.
   Max_Map_Length : constant := Max_Template_Names * (2 * Max_Normal_Length + 8);

   --  The names by line, as a normal form has them, but that a
   --  repetition's lines need not ascend: what is asked of a map is
   --  read from it.
   type Line_Names is record
      Text : Unbounded_String;
   end record
     with Predicate => Length (Text) <= Max_Map_Length;

   No_Names : constant Line_Names := (others => <>);

end Adi.Grid_Lines;
