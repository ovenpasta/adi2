--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;

package body Adi.Grid_Lines is

   function Is_Name_Start (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '_' or else Character'Pos (C) >= 128);

   function Is_Name_Char (C : Character) return Boolean is
     (Is_Name_Start (C) or else C in '0' .. '9' | '-');

   function Is_Name (Text : String) return Boolean is
      Lower : constant String := Ada.Characters.Handling.To_Lower (Text);
   begin
      if Text'Length = 0 or else Text'Length > Max_Name_Length
        or else (for some C of Text => not Is_Name_Char (C))
      then
         return False;
      end if;
      if Text (Text'First) = '-' then
         if Text'Length < 2
           or else not (Text (Text'First + 1) = '-'
                        or else Is_Name_Start (Text (Text'First + 1)))
         then
            return False;
         end if;
      elsif not Is_Name_Start (Text (Text'First)) then
         return False;
      end if;
      return Lower not in "span" | "auto" | "initial" | "inherit" | "unset"
                        | "default" | "revert" | "revert-layer";
   end Is_Name;

   function Image (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      return S (S'First + 1 .. S'Last);
   end Image;

   --  Whether Group, names joined by single spaces, holds Name.
   function Holds (Group : String; Name : String) return Boolean is
      Start : Positive := Group'First;
   begin
      for K in Group'First .. Group'Last + 1 loop
         if K > Group'Last or else Group (K) = ' ' then
            if Group (Start .. K - 1) = Name then
               return True;
            end if;
            Start := K + 1;
         end if;
      end loop;
      return False;
   end Holds;

   procedure Flush (B : in out Name_Builder) is
   begin
      if B.Line > 0 then
         if Length (B.Text) > 0 then
            Append (B.Text, '/');
         end if;
         Append (B.Text, Image (B.Line) & ' ' & To_String (B.Group));
      end if;
   end Flush;

   procedure Add (B : in out Name_Builder; Line : Positive; Name : String) is
   begin
      if not B.Ok then
         return;
      elsif Line > Max_Named_Line or else Line < B.Line then
         B.Ok := False;
      elsif Line = B.Line then
         if not Holds (To_String (B.Group), Name) then
            B.Line_Names := B.Line_Names + 1;
            B.Total := B.Total + 1;
            Append (B.Group, ' ' & Name);
         end if;
      else
         Flush (B);
         B.Line := Line;
         B.Group := To_Unbounded_String (Name);
         B.Line_Names := 1;
         B.Total := B.Total + 1;
      end if;
      if B.Line_Names > Max_Names_Per_Line or else B.Total > Max_Template_Names
      then
         B.Ok := False;
      end if;
   end Add;

   function Valid (B : Name_Builder) return Boolean is (B.Ok);

   function Normal_Form (B : Name_Builder) return String is
      Done : Name_Builder := B;
   begin
      Flush (Done);
      return To_String (Done.Text);
   end Normal_Form;

   function Read (Normal : String) return Line_Names is
      Map   : Line_Names;
      Last  : Natural := 0;
      K     : Natural := Normal'First;
   begin
      if Normal = "" then
         return No_Names;
      end if;
      Map.Text := To_Unbounded_String (Normal);
      while K <= Normal'Last loop
         --  The line number.
         declare
            Start : constant Positive := K;
            Line  : Natural := 0;
         begin
            while K <= Normal'Last and then Normal (K) in '0' .. '9' loop
               if Line > Max_Named_Line then
                  return No_Names;
               end if;
               Line := Line * 10 + (Character'Pos (Normal (K)) - Character'Pos ('0'));
               K := K + 1;
            end loop;
            if K = Start or else Line <= Last or else Line > Max_Named_Line
              or else K > Normal'Last or else Normal (K) /= ' '
            then
               return No_Names;
            end if;
            Last := Line;
            --  Its names, up to the next group.
            loop
               K := K + 1;
               declare
                  First : constant Positive := K;
               begin
                  while K <= Normal'Last and then Normal (K) not in ' ' | '/' loop
                     K := K + 1;
                  end loop;
                  if K = First
                    or else Natural (Map.Entries.Length) >= Max_Template_Names
                  then
                     return No_Names;
                  end if;
                  Map.Entries.Append
                    (Entry_Span'(Line  => Line,
                                 First => First - Normal'First + 1,
                                 Last  => K - 1 - Normal'First + 1));
               end;
               exit when K > Normal'Last or else Normal (K) = '/';
            end loop;
            K := K + 1;
         end;
      end loop;
      return Map;
   end Read;

   function Repeated
     (Names, Pattern : Line_Names; First, Last, Times : Positive) return Line_Names
   is
      use type Ada.Containers.Count_Type;
      Width : constant Positive := Last - First + 1;
      Room  : Natural := Max_Template_Names - Natural (Names.Entries.Length);
      Map   : Line_Names := (Text => Names.Text & Pattern.Text, others => <>);

      --  A name a line has already is given once.
      procedure Add (E : Entry_Span) is
         Name : constant String := Slice (Map.Text, E.First, E.Last);
      begin
         for Held of reverse Map.Entries loop
            exit when Held.Line < E.Line;
            if Slice (Map.Text, Held.First, Held.Last) = Name then
               return;
            end if;
         end loop;
         Map.Entries.Append (E);
      end Add;
   begin
      for E of Names.Entries loop
         if E.Line <= First then
            Add (E);
         end if;
      end loop;
      for T in 0 .. Times - 1 loop
         exit when Room = 0 or else Pattern.Entries.Length = 0;
         for E of Pattern.Entries loop
            exit when Room = 0;
            Add ((Line  => First + T * Width + E.Line - 1,
                  First => Length (Names.Text) + E.First,
                  Last  => Length (Names.Text) + E.Last));
            Room := Room - 1;
         end loop;
      end loop;
      for E of Names.Entries loop
         if E.Line > First then
            Add ((E.Line + (Times - 1) * Width, E.First, E.Last));
         end if;
      end loop;
      return Map;
   end Repeated;

   function Named
     (Map : Line_Names; E : Entry_Span; Name, Suffix : String) return Boolean
   is
     (E.Last - E.First + 1 = Name'Length + Suffix'Length
      and then Slice (Map.Text, E.First, E.First + Name'Length - 1) = Name
      and then Slice (Map.Text, E.First + Name'Length, E.Last) = Suffix);

   function Count (Map : Line_Names; Name : String; Suffix : String := "")
     return Natural
   is
      N : Natural := 0;
   begin
      for E of Map.Entries loop
         if Named (Map, E, Name, Suffix) then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Count;

   procedure Find
     (Map    : Line_Names;
      Name   : String;
      Suffix : String;
      Lines  : out Line_Array;
      Count  : out Natural) is
   begin
      Lines := [others => 1];
      Count := 0;
      for E of Map.Entries loop
         if Named (Map, E, Name, Suffix) and then Count < Lines'Last then
            Count := Count + 1;
            Lines (Count) := E.Line;
         end if;
      end loop;
   end Find;

end Adi.Grid_Lines;
