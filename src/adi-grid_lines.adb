--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;

package body Adi.Grid_Lines with SPARK_Mode is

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

   --  A line a map holds: one named, or that of a repetition.
   subtype Map_Line is Positive range 1 .. 3 * Max_Named_Line;

   --  N in decimal.
   function Image (N : Natural) return String
   with Pre  => N <= Map_Line'Last,
        Post => Image'Result'Length in 1 .. 6
                and then (if N <= Max_Named_Line then Image'Result'Length <= 5)
   is
      Digit : constant String := "0123456789";
      --  10 to the power I; WebAssembly's runtime has no "**" for it.
      Power : constant array (1 .. 6) of Positive :=
        [10, 100, 1_000, 10_000, 100_000, 1_000_000] with Ghost;
      S     : String (1 .. 6) := [others => '0'];
      First : Positive := 6;
      Rest  : Natural := N;
   begin
      loop
         pragma Loop_Invariant
           (First in 1 .. 6 and then Rest < Power (First)
            and then (if N <= Max_Named_Line then
                        (First = 6 and then Rest <= 65_537)
                        or else (First = 5 and then Rest <= 6_553)
                        or else (First = 4 and then Rest <= 655)
                        or else (First = 3 and then Rest <= 65)
                        or else (First = 2 and then Rest <= 6)));
         pragma Loop_Variant (Decreases => First);
         S (First) := Digit (Rest mod 10 + 1);
         Rest := Rest / 10;
         exit when Rest = 0;
         First := First - 1;
      end loop;
      return S (First .. 6);
   end Image;

   --  Whether Group, names joined by single spaces, holds Name.
   function Holds (Group : String; Name : String) return Boolean
   with Pre => Group'First = 1 and then Group'Last < Positive'Last - 1
   is
      Start : Positive := Group'First;
   begin
      for K in Group'First .. Group'Last + 1 loop
         pragma Loop_Invariant (Start in Group'First .. K);
         if K > Group'Last or else Group (K) = ' ' then
            if Group (Start .. K - 1) = Name then
               return True;
            end if;
            Start := K + 1;
         end if;
      end loop;
      return False;
   end Holds;

   --  B's text with the group it is gathering.
   function Flushed (B : Name_Builder) return Unbounded_String
   with Post => Length (Flushed'Result) <= B.Total * (Max_Name_Length + 7)
   is
   begin
      return Text : Unbounded_String := B.Text do
         if B.Line > 0 then
            if Length (Text) > 0 then
               Append (Text, '/');
            end if;
            Append (Text, Image (B.Line));
            Append (Text, ' ');
            Append (Text, B.Group);
         end if;
      end return;
   end Flushed;

   procedure Add (B : in out Name_Builder; Line : Positive; Name : String) is
   begin
      if not B.Ok then
         return;
      elsif Line > Max_Named_Line or else Line < B.Line then
         B.Ok := False;
      elsif Line = B.Line then
         if not Holds (To_String (B.Group), Name) then
            B := (B with delta
                    Group      => B.Group & ' ' & Name,
                    Line_Names => B.Line_Names + 1,
                    Total      => B.Total + 1,
                    Ok         => B.Line_Names < Max_Names_Per_Line
                                  and then B.Total < Max_Template_Names);
         end if;
      else
         B := (Text       => Flushed (B),
               Line       => Line,
               Group      => To_Unbounded_String (Name),
               Line_Names => 1,
               Total      => B.Total + 1,
               Ok         => B.Total < Max_Template_Names);
      end if;
   end Add;

   function Valid (B : Name_Builder) return Boolean is (B.Ok);

   function Normal_Form (B : Name_Builder) return String is
     (To_String (Flushed (B)));

   --  A name of a map: its line, and its places in the map's text,
   --  counted from 1.
   type Entry_Span is record
      Line        : Map_Line := 1;
      First, Last : Positive := 1;
   end record;

   subtype Entry_Count is Natural range 0 .. Max_Template_Names;
   type Entry_Array is array (1 .. Max_Template_Names) of Entry_Span;

   function Char_At (Text : String; Place : Positive) return Character is
     (Text (Text'First + (Place - 1)))
   with Pre => Place <= Text'Length;

   --  The places First .. Last of Text.
   function Part (Text : String; First : Positive; Last : Natural) return String is
     (if First > Last then "" else Text (Text'First + (First - 1) .. Text'First + (Last - 1)))
   with Pre => First - 1 <= Last and then Last <= Text'Length;

   --  Entries (1 .. Count) are names of Text.
   function Within (Text : String; Entries : Entry_Array; Count : Entry_Count) return Boolean is
     (for all I in 1 .. Count =>
        Entries (I).First <= Entries (I).Last and then Entries (I).Last <= Text'Length);

   --  The names of Text, by line in the order it has them. Ok is False
   --  for text that is no map; for Normal, also for one that is no
   --  normal form: a line past Max_Named_Line, or lines not ascending.
   procedure Scan
     (Text    : String;
      Normal  : Boolean;
      Entries : out Entry_Array;
      Count   : out Entry_Count;
      Ok      : out Boolean)
   with Pre  => Text'Length <= Max_Map_Length,
        Post => Within (Text, Entries, Count)
                and then (if Ok and then Normal then
                            (for all I in 1 .. Count => Entries (I).Line <= Max_Named_Line))
   is
      Most : constant Positive := (if Normal then Max_Named_Line else Map_Line'Last);
      Last : Natural := 0;
      --  Characters of Text read.
      K    : Natural := 0;

      function At_K return Character is (Char_At (Text, K + 1))
      with Pre => K < Text'Length;
   begin
      Entries := [others => <>];
      Count := 0;
      Ok := False;
      while K < Text'Length loop
         pragma Loop_Invariant
           (Within (Text, Entries, Count)
            and then (if Normal then
                        (for all I in 1 .. Count => Entries (I).Line <= Max_Named_Line)));
         pragma Loop_Variant (Increases => K);
         --  The line number.
         declare
            Start : constant Natural := K;
            Line  : Natural := 0;
         begin
            while K < Text'Length and then At_K in '0' .. '9' loop
               pragma Loop_Invariant (K >= Start and then Line <= Most * 10 + 9);
               pragma Loop_Variant (Increases => K);
               if Line > Most then
                  return;
               end if;
               Line := Line * 10 + (Character'Pos (At_K) - Character'Pos ('0'));
               K := K + 1;
            end loop;
            if K = Start or else Line = 0 or else Line > Most
              or else (Normal and then Line <= Last)
              or else K >= Text'Length or else At_K /= ' '
            then
               return;
            end if;
            Last := Line;
            --  Its names, up to the next group.
            loop
               pragma Loop_Invariant
                 (K > Start and then K < Text'Length
                  and then Within (Text, Entries, Count)
                  and then (if Normal then
                              (for all I in 1 .. Count => Entries (I).Line <= Max_Named_Line)));
               pragma Loop_Variant (Increases => K);
               K := K + 1;
               declare
                  First : constant Natural := K;
               begin
                  while K < Text'Length and then At_K not in ' ' | '/' loop
                     pragma Loop_Invariant (K >= First);
                     pragma Loop_Variant (Increases => K);
                     K := K + 1;
                  end loop;
                  if K = First or else Count >= Max_Template_Names then
                     return;
                  end if;
                  Count := Count + 1;
                  Entries (Count) := Entry_Span'(Line => Line, First => First + 1, Last => K);
               end;
               exit when K >= Text'Length or else At_K = '/';
            end loop;
            K := K + 1;
         end;
      end loop;
      Ok := True;
   end Scan;

   function Read (Normal : String) return Line_Names is
      Entries : Entry_Array;
      Count   : Entry_Count;
      Ok      : Boolean;
   begin
      if Normal = "" or else Normal'Length > Max_Normal_Length then
         return No_Names;
      end if;
      Scan (Normal, True, Entries, Count, Ok);
      return (if Ok then (Text => To_Unbounded_String (Normal)) else No_Names);
   end Read;

   --  Of the first Upto entries, those of a line up to First.
   function Leading (Entries : Entry_Array; First : Positive; Upto : Entry_Count)
     return Entry_Count
   is
     (if Upto = 0 then 0
      else Leading (Entries, First, Upto - 1) + (if Entries (Upto).Line <= First then 1 else 0))
   with Ghost,
        Post => Leading'Result <= Upto,
        Subprogram_Variant => (Decreases => Upto);

   --  The entries after Upto hold the rest of them at most.
   procedure Leading_Rest
     (Entries : Entry_Array; Count : Entry_Count; First : Positive; Upto : Entry_Count)
   with Ghost,
        Pre  => Upto <= Count,
        Post => Leading (Entries, First, Count) - Leading (Entries, First, Upto) <= Count - Upto,
        Subprogram_Variant => (Increases => Upto)
   is
   begin
      if Upto < Count then
         Leading_Rest (Entries, Count, First, Upto + 1);
      end if;
   end Leading_Rest;

   function Repeated
     (Names, Pattern : Line_Names; First, Last, Times : Positive) return Line_Names
   is
      Width : constant Positive := Last - First + 1;
      Outer : Entry_Array;
      Inner : Entry_Array;
      Outer_Count, Inner_Count : Entry_Count;
      Outer_Ok, Inner_Ok : Boolean;
   begin
      if Length (Names.Text) > Max_Normal_Length
        or else Length (Pattern.Text) > Max_Normal_Length
      then
         return No_Names;
      end if;
      declare
         --  The names of both, the pattern's after the others.
         Both  : constant String := To_String (Names.Text) & To_String (Pattern.Text);
         Shift : constant Natural := Length (Names.Text);
         Room  : Natural;
         Held  : Entry_Array;
         Count : Entry_Count := 0;
         Text  : Unbounded_String;
         --  The names Held may hold by now.
         Most  : Natural := 0 with Ghost;

         --  A name a line has already is given once.
         procedure Add (E : Entry_Span)
         with Pre  => Count < Max_Template_Names
                      and then E.First <= E.Last and then E.Last <= Both'Length
                      and then Within (Both, Held, Count),
              Post => Count in Count'Old .. Count'Old + 1
                      and then Within (Both, Held, Count)
         is
            Name : constant String := Part (Both, E.First, E.Last);
         begin
            for I in reverse 1 .. Count loop
               exit when Held (I).Line < E.Line;
               if Part (Both, Held (I).First, Held (I).Last) = Name then
                  return;
               end if;
            end loop;
            Count := Count + 1;
            Held (Count) := E;
         end Add;
      begin
         Scan (To_String (Names.Text), False, Outer, Outer_Count, Outer_Ok);
         Scan (To_String (Pattern.Text), False, Inner, Inner_Count, Inner_Ok);
         if not Outer_Ok then
            Outer_Count := 0;
         end if;
         if not Inner_Ok then
            Inner_Count := 0;
         end if;
         if (for some I in 1 .. Outer_Count => Outer (I).Line > Max_Named_Line)
           or else (for some I in 1 .. Inner_Count => Inner (I).Line > Max_Named_Line)
         then
            return No_Names;
         end if;
         Room := Max_Template_Names - Outer_Count;
         Held := [others => <>];
         for I in 1 .. Outer_Count loop
            if Outer (I).Line <= First then
               Add (Outer (I));
            end if;
            Most := Most + (if Outer (I).Line <= First then 1 else 0);
            pragma Loop_Invariant
              (Most = Leading (Outer, First, I) and then Count <= Most
               and then Within (Both, Held, Count));
         end loop;
         for T in 0 .. Times - 1 loop
            exit when Room = 0 or else Inner_Count = 0;
            pragma Loop_Invariant
              (Count <= Most + (Max_Template_Names - Outer_Count - Room)
               and then Room <= Max_Template_Names - Outer_Count
               and then Most = Leading (Outer, First, Outer_Count)
               and then Within (Both, Held, Count));
            for I in 1 .. Inner_Count loop
               exit when Room = 0;
               pragma Loop_Invariant
                 (Count <= Most + (Max_Template_Names - Outer_Count - Room)
                  and then Room in 1 .. Max_Template_Names - Outer_Count
                  and then Most <= Outer_Count
                  and then Within (Both, Held, Count));
               Add ((Line  => First + T * Width + Inner (I).Line - 1,
                     First => Shift + Inner (I).First,
                     Last  => Shift + Inner (I).Last));
               Room := Room - 1;
            end loop;
         end loop;
         for I in 1 .. Outer_Count loop
            pragma Loop_Invariant
              (Count <= Leading (Outer, First, Outer_Count)
                          + (Max_Template_Names - Outer_Count - Room)
                          + (I - 1 - Leading (Outer, First, I - 1))
               and then Room <= Max_Template_Names - Outer_Count
               and then Within (Both, Held, Count));
            Leading_Rest (Outer, Outer_Count, First, I);
            if Outer (I).Line > First then
               Add ((Outer (I).Line + (Times - 1) * Width, Outer (I).First, Outer (I).Last));
            end if;
         end loop;

         --  The names held, a group for each run of them on one line.
         for I in 1 .. Count loop
            pragma Loop_Invariant
              (Length (Text) <= (I - 1) * (2 * Max_Normal_Length + 8));
            if I > 1 and then Held (I).Line = Held (I - 1).Line then
               Append (Text, ' ');
            else
               if I > 1 then
                  Append (Text, '/');
               end if;
               Append (Text, Image (Held (I).Line));
               Append (Text, ' ');
            end if;
            Append (Text, Part (Both, Held (I).First, Held (I).Last));
         end loop;
         return (Text => Text);
      end;
   end Repeated;

   function Named
     (Text : String; E : Entry_Span; Name, Suffix : String) return Boolean
   is
     (Name'Length <= E.Last - E.First + 1
      and then Suffix'Length = E.Last - E.First + 1 - Name'Length
      and then Part (Text, E.First, E.First + Name'Length - 1) = Name
      and then Part (Text, E.First + Name'Length, E.Last) = Suffix)
   with Pre => Text'Length <= Max_Map_Length
               and then E.First <= E.Last and then E.Last <= Text'Length;

   function Count (Map : Line_Names; Name : String; Suffix : String := "")
     return Natural
   is
      Text    : constant String := To_String (Map.Text);
      Entries : Entry_Array;
      Held    : Entry_Count;
      Ok      : Boolean;
      N       : Natural := 0;
   begin
      Scan (Text, False, Entries, Held, Ok);
      if not Ok then
         return 0;
      end if;
      for I in 1 .. Held loop
         pragma Loop_Invariant (N < I);
         if Named (Text, Entries (I), Name, Suffix) then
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
      Count  : out Natural)
   is
      Text    : constant String := To_String (Map.Text);
      Entries : Entry_Array;
      Held    : Entry_Count;
      Ok      : Boolean;
   begin
      Lines := [others => 1];
      Count := 0;
      Scan (Text, False, Entries, Held, Ok);
      if not Ok then
         return;
      end if;
      for I in 1 .. Held loop
         pragma Loop_Invariant (Count < I);
         if Named (Text, Entries (I), Name, Suffix) and then Count < Lines'Last then
            Count := Count + 1;
            Lines (Count) := Entries (I).Line;
         end if;
      end loop;
   end Find;

end Adi.Grid_Lines;
