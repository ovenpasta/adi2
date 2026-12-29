--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Hashed_Maps;

with Ada.Calendar;
with Ada.Characters.Handling;
with Ada.Numerics;
with Ada.Containers;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;

with Adi.Capped;
with Adi.CSS_Calc;
with Adi.CSS_Color;
with Adi.CSS_Media;
with Adi.CSS_Styles;    use Adi.CSS_Styles;
with Adi.CSS_Styles.Rule_Pools; use Adi.CSS_Styles.Rule_Pools;
with Adi.Log;
with Adi.Style_Merge;
with Adi.Widget;        use Adi.Widget;
with Adi.Widget.Window_Bridge;
pragma Elaborate_All (Adi.Widget.Window_Bridge);
with Adi.Widget_Properties;
with Adi.Widget_Styles; use Adi.Widget_Styles;

with Adi.Grid_Areas;
with Adi.Build_Profile;
with Adi.Value_Arenas;
with Adi.Grid_Lines;
with Adi.UTF8;

package body Adi.CSS_Parser is

   package Arenas renames Adi.Value_Arenas;

   --  Whether what a sheet drops is written to the log. A load that asks
   --  for silence turns it off for its own parse; the counts are kept
   --  either way.
   Reporting : Boolean := True;

   --  Whether the sheet being read is a document's, for the HTML view,
   --  rather than a widget stylesheet: some values only a document lays
   --  out (display: table), which a widget sheet refuses.
   Document_Sheet : Boolean := False;

   --  Whether the document whose sheet is being read is in quirks mode,
   --  where a number is a px length in the properties CSS Values 4
   --  appendix C names (Quirky_Lengths).
   Quirks_Mode : Boolean := False;

   --  What Parse_Length refuses in the declaration being read, set from
   --  its property (Apply_Declaration): in a document's sheet, and in
   --  a track list, a number other than 0 without a unit, which a widget
   --  sheet takes as px; and a negative amount. A calc() that comes out
   --  negative is left to the layout.
   Refuse_Unitless : Boolean := False;
   Refuse_Negative : Boolean := False;

   procedure Report (Message : String) is
   begin
      Reports_Made := Reports_Made + 1;
      if Reporting then
         Adi.Log.Warning (Message);
      end if;
   end Report;

   --  Text a report quotes, its first Max_Report_Quote characters: the
   --  text is a sheet's, as long as it, and a report is built whether
   --  or not it is logged.
   function Shown (Text : String) return String is
     (if Text'Length <= Max_Report_Quote then Text
      else Text (Text'First .. Text'First + Max_Report_Quote - 1) & "...");

   --  Shown (Text) appended to Message: a report built on the heap, so
   --  no frame holds text sized by the sheet.
   procedure Append_Shown (Message : in out Unbounded_String; Text : String) is
   begin
      if Text'Length <= Max_Report_Quote then
         Append (Message, Text);
      else
         Append (Message, Text (Text'First .. Text'First + Max_Report_Quote - 1));
         Append (Message, "...");
      end if;
   end Append_Shown;

   package Fix renames Ada.Strings.Fixed;
   package Char renames Ada.Characters.Handling;

   use type Ada.Calendar.Time;
   use type Ada.Containers.Count_Type;

   type Selector_Style is record
      Kind   : Selector_Kind := Class_Selector;
      Name   : Unbounded_String;
      Styles : Adi.Widget.Part_Style_Array := Adi.Widget.Empty_Part_Styles;
   end record;

   Empty_Selector_Style : constant Selector_Style :=
     (Kind   => Class_Selector,
      Name   => Null_Unbounded_String,
      Styles => Adi.Widget.Empty_Part_Styles);

   --  The styles a build has under construction, one entry per selector
   --  and in step with Stylesheet_Impl.Selectors.
   package Part_Style_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type   => Positive,
      Element_Type => Part_Style_Array);

   function Selector_Entry_Bytes return Natural is
     (Selector_Style'Max_Size_In_Storage_Elements);

   package Selector_Style_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive,
      Element_Type => Selector_Style);

   --  The selector name lives in the text store, so a binding holds an
   --  id and no controlled component.
   type Binding is record
      Kind   : Selector_Kind := Class_Selector;
      Name   : CSS_Text_Id := No_CSS_Text;
      Target : Adi.Widget.Widget_Handle := Adi.Widget.Null_Handle;
   end record;

   --  Probed_Bindings counts every stored key the map compares against,
   --  over every bind, every prune and every lookup, on every source or
   --  sheet alive in the process. A bucket's worth per operation while
   --  the lookup is a hash; every binding held were it ever a scan.
   function Same_Target (A, B : Adi.Widget.Widget_Handle) return Boolean is
   begin
      Probed_Bindings := Probed_Bindings + 1;
      return Adi.Widget."=" (A, B);
   end Same_Target;

   package Binding_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type        => Adi.Widget.Widget_Handle,
      Element_Type    => Binding,
      Hash            => Adi.Widget.Hash,
      Equivalent_Keys => Same_Target);

   --  A walk over the bindings takes a copy first. Applying one styles
   --  a widget, and anything that destroys a widget re-enters
   --  Prune_Widget, which Excludes from the map and frees the very node
   --  a cursor would be standing in -- leaving the walk to read it.
   --  A cursor loop takes no tampering lock, so nothing reports that.
   --  One vector, capacity reserved once, and its own finalization
   --  releases it however the walk ends.
   package Binding_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Binding);

   function Snapshot (M : Binding_Maps.Map) return Binding_Vectors.Vector is
   begin
      return Result : Binding_Vectors.Vector do
         Result.Reserve_Capacity (M.Length);
         for B of M loop
            Result.Append (B);
         end loop;
      end return;
   end Snapshot;

   --  Custom properties by name: a sheet may define thousands, and each
   --  var() looks one up.
   package Variable_Maps renames Custom_Property_Maps;

   --  Where a selector sits in Selectors, by its lowered and trimmed
   --  name. One map per kind, so a lookup hashes the name as given
   --  rather than a name the kind was pasted onto.
   package Selector_Index_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Positive,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   type Selector_Index_Array is
     array (Selector_Kind) of Selector_Index_Maps.Map;

   type Stylesheet_Impl is new Sheet_Impl_Base with record
      Selectors      : Selector_Style_Vectors.Vector;
      Selector_Index : Selector_Index_Array;
      Root_Target    : Adi.Widget.Widget_Handle := Adi.Widget.Null_Handle;
      --  The binding in force for each widget: what Bind writes, what
      --  a root handover restyles from, and what a reload replays.
      Effective      : Binding_Maps.Map;
      Metadata       : Stylesheet_Metadata := (others => <>);
      Variables      : Variable_Maps.Map;
      Source_Path    : Unbounded_String;
      Last_Modified  : Ada.Calendar.Time :=
        Ada.Calendar.Time_Of (1901, 1, 1, 0.0);
      Last_Error     : Unbounded_String;
   end record;

   type Parsed_Selector is record
      Kind       : Selector_Kind := Class_Selector;
      Name       : Unbounded_String;
      Part       : Part_Kind := Main_Part;
      Selector   : State_Selector := Any_State;
      Has_State  : Boolean := False;
   end record;

   --  Style is a span of the pool the parse fills.
   type Parsed_Rule is record
      Sel   : Parsed_Selector;
      Style : Rule_Span := Empty_Span;
      --  The selector as written, and whether Sel holds it; kept only by
      --  a parse that keeps every selector.
      Text    : Unbounded_String;
      Has_Sel : Boolean := True;
      --  The block's !important declarations, which a parse keeping
      --  every selector holds as a rule of their own after the rest.
      Important : Boolean := False;
      --  Kept as written by a parse keeping every selector: its custom
      --  properties, and its declarations that name a var().
      Customs, Pending : Declaration_Vectors.Vector;
   end record;

   package Parsed_Rule_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive,
      Element_Type => Parsed_Rule);

   type Parsed_Length is record
      Amount : Float := 0.0;
      Unit   : CSS_Unit := Px;
   end record;

   package Length_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive,
      Element_Type => Parsed_Length);

   package Token_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive,
      Element_Type => Unbounded_String);

   package Layer_Vectors is new Ada.Containers.Vectors (Positive, Background_Layer);

   --  What a Rule_Sheet holds: the rules each selector's main part
   --  folds to, indexed by name exactly as a Stylesheet indexes its
   --  selectors, each a span of the sheet's pool.
   package Rules_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Rule_Span);

   package Natural_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Natural);

   type Written_Rule is record
      Selector  : Unbounded_String;
      Rules     : Rule_Span := Empty_Span;
      Important : Boolean := False;
      Customs, Pending : Declaration_Vectors.Vector;
   end record;

   package Written_Rule_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Written_Rule);

   type Rule_Sheet_Data is limited record
      --  The slots of every rule held, Written's and Rules'.
      Slots         : Rule_Pool;
      Rules         : Rules_Vectors.Vector;
      --  Every rule, one per selector of a group, in the order written.
      Written       : Written_Rule_Vectors.Vector;
      Index         : Selector_Index_Array;
      Has_Root_Size : Boolean := False;
      --  Rules the last load left out past Max_Document_Rules.
      Left_Out      : Natural := 0;
      Root_Size     : Length_Value := Default_Font_Size;
      Last_Error    : Unbounded_String;
      Initial       : Custom_Property_Maps.Map;
   end record;

   type Stylesheet_Impl_Ptr is access all Stylesheet_Impl;

   --  What the sheet's handle names, or null once it is destroyed --
   --  which is what a copy of a destroyed sheet gets, in place of a
   --  pointer into freed memory.
   function Impl_Of (Sheet : Stylesheet) return Stylesheet_Impl_Ptr is
      P : constant Sheet_Impl_Access := Sheet_Stores.Get (Sheet.Id);
   begin
      if P = null then
         return null;
      end if;
      return Stylesheet_Impl (P.all)'Unchecked_Access;
   end Impl_Of;

   procedure Prune_Widget (Impl : Stylesheet_Impl_Ptr;
                           H    : Adi.Widget.Widget_Handle) is
   begin
      Impl.Effective.Exclude (H);

      if Impl.Root_Target = H then
         Impl.Root_Target := Adi.Widget.Null_Handle;
      end if;
   end Prune_Widget;

   procedure On_Widget_Destroyed (H : Adi.Widget.Widget_Handle) is
      procedure Prune_One (Id  : Sheet_Stores.Object_Id;
                           Obj : not null Sheet_Impl_Access) is
         pragma Unreferenced (Id);
      begin
         Prune_Widget (Stylesheet_Impl (Obj.all)'Unchecked_Access, H);
      end Prune_One;

      procedure Prune_All is new Sheet_Stores.For_Each_Alive (Prune_One);
   begin
      Prune_All;
   end On_Widget_Destroyed;

   function Binding_Count (Sheet : Stylesheet) return Natural is
     (if Impl_Of (Sheet) = null then 0
      else Natural (Impl_Of (Sheet).Effective.Length));

   function Live_Impl_Count return Natural is
      N : Natural := 0;

      procedure Count_One (Id  : Sheet_Stores.Object_Id;
                           Obj : not null Sheet_Impl_Access) is
         pragma Unreferenced (Id, Obj);
      begin
         N := N + 1;
      end Count_One;

      procedure Count_All is new Sheet_Stores.For_Each_Alive (Count_One);
   begin
      Count_All;
      return N;
   end Live_Impl_Count;

   function Is_Valid (Sheet : Stylesheet) return Boolean is
     (Sheet_Stores.Is_Valid (Sheet.Id));

   function Selector_Count (Sheet : Stylesheet) return Natural is
     (if Impl_Of (Sheet) = null then 0
      else Natural (Impl_Of (Sheet).Selectors.Length));

   --  As every other read of a sheet does, these answer for a sheet that
   --  holds nothing rather than reaching through a stale handle.
   function Selector_Kind_At (Sheet : Stylesheet;
                              Index : Positive) return Selector_Kind is
     (if Impl_Of (Sheet) = null then Tag_Selector
      else Impl_Of (Sheet).Selectors (Index).Kind);

   function Selector_Name_At (Sheet : Stylesheet;
                              Index : Positive) return String is
     (if Impl_Of (Sheet) = null then ""
      else To_String (Impl_Of (Sheet).Selectors (Index).Name));

   procedure Destroy (Sheet : in out Stylesheet) is
   begin
      --  Nothing is pinned, so the store frees here rather than at a
      --  later Pump; a second call finds the handle stale and does
      --  nothing, as does a call on a copy.
      Sheet_Stores.Request_Destroy (Sheet.Id);
      Sheet.Id := Sheet_Stores.Null_Id;
   end Destroy;

   procedure Ensure_Impl (Sheet : in out Stylesheet) is
   begin
      if Impl_Of (Sheet) = null then
         Sheet.Id := Sheet_Stores.Register (new Stylesheet_Impl);
      end if;
   end Ensure_Impl;

   procedure Apply_Metadata_To_Widget
     (Metadata : Stylesheet_Metadata;
      W        : in out Adi.Widget.Widget'Class) is
   begin
      if Metadata.Has_Root_Style then
         Set_Part_Styles (W, Metadata.Root_Styles);
      end if;
   end Apply_Metadata_To_Widget;

   --  The sheet's side of the fold: which metadata it carries and which
   --  widget it holds as its root. Adi.Style_Merge carries the fold
   --  itself, which Adi.CSS_Source answers a binding with too.
   function Root_Merged_Styles
     (Impl   : Stylesheet_Impl;
      Target : Adi.Widget.Widget_Handle;
      Styles : Part_Style_Array) return Part_Style_Array
   is (Adi.Style_Merge.Root_Merged_Styles
         (Has_Root_Style => Impl.Metadata.Has_Root_Style,
          Root_Styles    => Impl.Metadata.Root_Styles,
          Root_Target    => Impl.Root_Target,
          Target         => Target,
          Styles         => Styles));

   function Lower (S : String) return String is (Char.To_Lower (S));

   function Trimmed (S : String) return String is
      First : Positive := S'First;
      Last  : Natural  := S'Last;
   begin
      while First <= Last
        and then (S (First) = ' '  or else S (First) = ASCII.HT
                  or else S (First) = ASCII.LF or else S (First) = ASCII.CR)
      loop
         First := First + 1;
      end loop;
      while Last >= First
        and then (S (Last) = ' '  or else S (Last) = ASCII.HT
                  or else S (Last) = ASCII.LF or else S (Last) = ASCII.CR)
      loop
         Last := Last - 1;
      end loop;
      return (if First > Last then "" else S (First .. Last));
   end Trimmed;

   function Ends_With (S, Suffix : String) return Boolean is
   begin
      if Suffix'Length = 0 then
         return True;
      end if;

      if S'Length < Suffix'Length then
         return False;
      end if;

      return S (S'Last - Suffix'Length + 1 .. S'Last) = Suffix;
   end Ends_With;

   function Is_Whitespace (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   --  CSS white space, a form feed among it.
   function Is_CSS_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   --  The ';' at or after From that ends a declaration or statement in
   --  Text: one outside strings, parentheses and brackets, as in
   --  content: ";" or url(data:...;base64,...); a string left open ends
   --  with its line. 0 when none does.
   function Declaration_End (Text : String; From : Positive) return Natural is
      Depth : Natural := 0;
      Quote : Character := ASCII.NUL;
      I     : Natural := From;
   begin
      while I <= Text'Last loop
         declare
            C : constant Character := Text (I);
         begin
            if C = '\' then
               --  An escape: a hex one with the space that may end it, a
               --  line break, or one character.
               if I + 1 <= Text'Last and then Text (I + 1) in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' then
                  declare
                     Hex_Count : Natural := 0;
                  begin
                     while Hex_Count < 6 and then I + 1 <= Text'Last
                       and then Text (I + 1) in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F'
                     loop
                        I := I + 1;
                        Hex_Count := Hex_Count + 1;
                     end loop;
                  end;
                  if I + 2 <= Text'Last and then Text (I + 1) = ASCII.CR and then Text (I + 2) = ASCII.LF then
                     I := I + 2;
                  elsif I + 1 <= Text'Last and then Is_Whitespace (Text (I + 1)) then
                     I := I + 1;
                  end if;
               elsif I + 2 <= Text'Last and then Text (I + 1) = ASCII.CR and then Text (I + 2) = ASCII.LF then
                  I := I + 2;
               else
                  I := I + 1;
               end if;
            elsif Quote /= ASCII.NUL then
               --  A string left open ends with its line, as CSS reads it.
               if C = Quote or else C = ASCII.LF or else C = ASCII.CR then
                  Quote := ASCII.NUL;
               end if;
            elsif C = '"' or else C = ''' then
               Quote := C;
            elsif C = '(' or else C = '[' then
               Depth := Depth + 1;
            elsif (C = ')' or else C = ']') and then Depth > 0 then
               Depth := Depth - 1;
            elsif C = ';' and then Depth = 0 then
               return I;
            end if;
         end;
         I := I + 1;
      end loop;
      return 0;
   end Declaration_End;

   function Strip_Comments (Content : String) return String is
      Result : Unbounded_String;
      I      : Positive := Content'First;
      Next   : Positive;

      function Is_Name_Char (C : Character) return Boolean is
        (C in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '-'
         or else Character'Pos (C) >= 128);

      --  Whether a name, an escape or a number starts at From.
      function Starts_Token (From : Positive) return Boolean is
         J : Positive := From;
      begin
         if Is_Name_Char (Content (J)) or else Content (J) = '\' then
            return True;
         end if;
         if Content (J) = '+' and then J < Content'Last then
            J := J + 1;
         end if;
         if Content (J) = '.' and then J < Content'Last then
            J := J + 1;
         end if;
         return Content (J) in '0' .. '9';
      end Starts_Token;
   begin
      while I <= Content'Last loop
         Next := I + 1;
         if Content (I) = '/'
           and then Next <= Content'Last
           and then Content (Next) = '*'
         then
            declare
               Before : constant Natural := I - 1;
            begin
               while I < Content'Last and then Content (I .. I + 1) = "/*"
               loop
                  Next := I + 2;
                  while Next < Content'Last
                    and then Content (Next .. Next + 1) /= "*/"
                  loop
                     Next := Next + 1;
                  end loop;
                  I := Next + 2;
               end loop;
               if Before >= Content'First
                 and then I <= Content'Last
                 and then Is_Name_Char (Content (Before))
                 and then Starts_Token (I)
               then
                  Append (Result, ' ');
               end if;
            end;
         else
            if Content (I) in '"' | ''' then
               while Next <= Content'Last
                 and then Content (Next) not in
                            Content (I) | ASCII.LF | ASCII.CR | ASCII.FF
               loop
                  if Content (Next) /= '\' then
                     Next := Next + 1;
                  elsif Next + 2 <= Content'Last
                    and then Content (Next + 1 .. Next + 2)
                               = ASCII.CR & ASCII.LF
                  then
                     Next := Next + 3;
                  else
                     Next := Next + 2;
                  end if;
               end loop;
               if Next <= Content'Last and then Content (Next) = Content (I)
               then
                  Next := Next + 1;
               end if;
            elsif I + 3 <= Content'Last
              and then Lower (Content (I .. I + 3)) = "url("
              and then (I = Content'First
                        or else not Is_Name_Char (Content (I - 1)))
            then
               Next := I + 4;
               while Next <= Content'Last
                 and then Is_Whitespace (Content (Next))
               loop
                  Next := Next + 1;
               end loop;
               if Next <= Content'Last
                 and then Content (Next) not in '"' | ''' | ')'
               then
                  while Next <= Content'Last and then Content (Next) /= ')'
                  loop
                     Next := Next + (if Content (Next) = '\' then 2 else 1);
                  end loop;
                  Next := Next + 1;
               end if;
            elsif Content (I) = '\' then
               Next := I + 2;
            end if;
            Next := Positive'Min (Next, Content'Last + 1);
            Append (Result, Content (I .. Next - 1));
            I := Next;
         end if;
      end loop;

      return To_String (Result);
   end Strip_Comments;

   function Parse_Number (S : String; Value : out Float) return Boolean is
      T          : constant String := Trimmed (S);
      P          : Positive := T'First;
      Int_Count  : Natural := 0;
      Frac_Count : Natural := 0;

      function Digit_At (I : Positive) return Boolean is
        (I <= T'Last and then T (I) in '0' .. '9');
   begin
      Value := 0.0;
      if T'Length = 0 then
         return False;
      end if;
      if T (P) in '+' | '-' then
         P := P + 1;
      end if;
      while Digit_At (P) loop
         P := P + 1;
         Int_Count := Int_Count + 1;
      end loop;
      if P <= T'Last and then T (P) = '.' then
         P := P + 1;
         while Digit_At (P) loop
            P := P + 1;
            Frac_Count := Frac_Count + 1;
         end loop;
         if Frac_Count = 0 then
            return False;
         end if;
      end if;
      if Int_Count + Frac_Count = 0 then
         return False;
      end if;
      if P <= T'Last and then T (P) in 'e' | 'E' then
         P := P + 1;
         if P <= T'Last and then T (P) in '+' | '-' then
            P := P + 1;
         end if;
         if not Digit_At (P) then
            return False;
         end if;
         while Digit_At (P) loop
            P := P + 1;
         end loop;
      end if;
      if P <= T'Last then
         return False;
      end if;

      declare
         --  Float'Value wants a digit before the point.
         Image : Unbounded_String := To_Unbounded_String (T);
      begin
         if Int_Count = 0 then
            Insert (Image, (if T (T'First) in '+' | '-' then 2 else 1), "0");
         end if;
         Value := Float'Value (To_String (Image));
      end;
      --  Float'Value reads an exponent past Float's range as infinite.
      if not Value'Valid then
         Value := 0.0;
         return False;
      end if;
      return True;
   exception
      when Constraint_Error =>
         Value := 0.0;
         return False;
   end Parse_Number;

   --  An <angle>, in degrees.
   function Parse_Angle (S : String; Degrees : out Float) return Boolean is
      V : constant String := Lower (Trimmed (S));

      function Is_In (Unit : String) return Boolean is
        (Ends_With (V, Unit)
         and then Parse_Number (V (V'First .. V'Last - Unit'Length), Degrees));
   begin
      Degrees := 0.0;
      if Is_In ("grad") then
         Degrees := Degrees * 360.0 / 400.0;
      elsif Is_In ("rad") then
         Degrees := Degrees * 180.0 / Ada.Numerics.Pi;
      elsif Is_In ("turn") then
         Degrees := Degrees * 360.0;
      else
         return Is_In ("deg");
      end if;
      return True;
   end Parse_Angle;

   function Parse_Integer (S : String; Value : out Integer) return Boolean is
   begin
      Value := Integer'Value (Trimmed (S));
      return True;
   exception
      when others =>
         return False;
   end Parse_Integer;

   --  A CSS <integer>: an optional sign and decimal digits, nothing
   --  else; past Integer's range it saturates, as browsers clamp it.
   function CSS_Integer (S : String; Value : out Integer) return Boolean is
      T     : constant String := Trimmed (S);
      First : Positive := T'First;
   begin
      Value := 0;
      if T'Length > 0 and then T (First) in '+' | '-' then
         First := First + 1;
      end if;
      if First > T'Last or else (for some C of T (First .. T'Last) => C not in '0' .. '9') then
         return False;
      end if;
      declare
         Negative : constant Boolean := T (T'First) = '-';
      begin
         for C of T (First .. T'Last) loop
            if Negative then
               Value := (if Value < (Integer'First + (Character'Pos (C) - Character'Pos ('0'))) / 10
                         then Integer'First
                         else Value * 10 - (Character'Pos (C) - Character'Pos ('0')));
            else
               Value := (if Value > (Integer'Last - (Character'Pos (C) - Character'Pos ('0'))) / 10
                         then Integer'Last
                         else Value * 10 + (Character'Pos (C) - Character'Pos ('0')));
            end if;
         end loop;
      end;
      return True;
   end CSS_Integer;

   --  A <number> no less than Least: as Parse_Number reads it, or a
   --  math function resolving to one, which is not refused below Least
   --  but taken as Least (CSS Values 4, 10.12).
   function Number_Value
     (S : String; Value : out Float; Least : Float := Float'First) return Boolean is
   begin
      if Parse_Number (S, Value) then
         return Value >= Least;
      elsif not Adi.CSS_Calc.Is_Math_Function (Trimmed (S))
        or else not Adi.CSS_Calc.Parse_Number (S, Value)
      then
         return False;
      end if;
      Value := Float'Max (Least, Value);
      return True;
   end Number_Value;

   --  A math function resolving to a number, taken as a CSS <integer>
   --  (CSS Values 4, 10.9): rounded to the nearest, half up, saturating.
   function Integer_Calc (S : String; Value : out Integer) return Boolean is
      F : Float;
   begin
      Value := 0;
      if not Adi.CSS_Calc.Is_Math_Function (Trimmed (S))
        or else not Adi.CSS_Calc.Parse_Number (S, F)
      then
         return False;
      end if;
      F := Float'Floor (F + 0.5);
      Value :=
        (if F >= Float (Integer'Last) then Integer'Last
         elsif F <= Float (Integer'First) then Integer'First
         else Integer (F));
      return True;
   end Integer_Calc;

   function Parse_Natural (S : String; Value : out Natural) return Boolean is
      I : Integer;
   begin
      if not Parse_Integer (S, I) or else I < 0 then
         return False;
      end if;

      Value := Natural (I);
      return True;
   end Parse_Natural;

   --  Where a value's "!important" starts, spaces and case aside; 0 for
   --  a value without one.
   function Important_Mark (Value : String) return Natural is
      L : constant String := Lower (Value);
      K : Natural := L'Last;
   begin
      if L'Length < 10 or else L (L'Last - 8 .. L'Last) /= "important" then
         return 0;
      end if;
      K := L'Last - 9;
      while K >= L'First and then Is_Whitespace (L (K)) loop
         K := K - 1;
      end loop;
      --  L is indexed from 1, Value from wherever its slice starts.
      return (if K >= L'First and then L (K) = '!' then Value'First + (K - L'First) else 0);
   end Important_Mark;

   --  Whether Name: Value, importance aside, is `box-sizing: border-box`
   --  in a widget sheet: what a widget's box is, so the sheet takes it
   --  without a report and it sets nothing.
   function Widget_Border_Box (Name, Value : String) return Boolean is
      Bang : constant Natural := Important_Mark (Value);
   begin
      return not Document_Sheet
        and then Lower (Trimmed (Name)) = "box-sizing"
        and then Lower (Trimmed (if Bang = 0 then Value
                                 else Value (Value'First .. Bang - 1))) = "border-box";
   end Widget_Border_Box;

   --  A comma-separated list's first item: the text before the first
   --  comma outside parentheses.
   function First_List_Item (V : String) return String is
      Depth : Natural := 0;
   begin
      for K in V'Range loop
         if V (K) = '(' then
            Depth := Depth + 1;
         elsif V (K) = ')' and then Depth > 0 then
            Depth := Depth - 1;
         elsif V (K) = ',' and then Depth = 0 then
            return V (V'First .. K - 1);
         end if;
      end loop;
      return V;
   end First_List_Item;

   --  "span N" with N positive.
   function Grid_Span_Of (LV : String; N : out Integer) return Boolean is
   begin
      N := 0;
      return LV'Length > 5
        and then LV (LV'First .. LV'First + 3) = "span"
        and then Is_Whitespace (LV (LV'First + 4))
        and then Parse_Integer (Trimmed (LV (LV'First + 5 .. LV'Last)), N)
        and then N > 0;
   end Grid_Span_Of;

   --  One <grid-line> (CSS Grid 8.3), Text as written: auto, an integer
   --  other than zero and a name in either order, either alone, or
   --  span beside a positive integer and a name; names keep their case.
   function Parse_Grid_Line (Text : String; Line : out Grid_Line_Value)
     return Boolean
   is
      type Token_Span is record
         First, Last : Positive := 1;
      end record;
      Tokens : array (1 .. 4) of Token_Span;
      Found  : Natural := 0;
      K      : Natural := Text'First;
      First  : Positive;
      Last   : Natural;
      Number : Integer := 0;
      Name   : Natural := 0;
      Span   : Boolean := False;
      Value  : Integer;
   begin
      Line := Auto_Grid_Line;
      while K <= Text'Last loop
         if Is_Whitespace (Text (K)) then
            K := K + 1;
         else
            if Found = Tokens'Last then
               return False;
            end if;
            Found := Found + 1;
            Tokens (Found).First := K;
            while K <= Text'Last and then not Is_Whitespace (Text (K)) loop
               K := K + 1;
            end loop;
            Tokens (Found).Last := K - 1;
         end if;
      end loop;
      if Found = 0 or else Found > 3 then
         return False;
      end if;

      First := 1;
      Last := Found;
      if Found = 1
        and then Lower (Text (Tokens (1).First .. Tokens (1).Last)) = "auto"
      then
         return True;
      elsif Lower (Text (Tokens (1).First .. Tokens (1).Last)) = "span" then
         Span := True;
         First := 2;
      elsif Lower (Text (Tokens (Found).First .. Tokens (Found).Last)) = "span" then
         Span := True;
         Last := Found - 1;
      end if;
      if First > Last or else Last - First > 1 then
         return False;
      end if;

      for T in First .. Last loop
         declare
            Word : String renames Text (Tokens (T).First .. Tokens (T).Last);
         begin
            if CSS_Integer (Word, Value) then
               if Number /= 0 or else Value = 0 or else (Span and then Value < 0) then
                  return False;
               end if;
               Number := Value;
            elsif Adi.Grid_Lines.Is_Name (Word) then
               if Name /= 0 then
                  return False;
               end if;
               Name := T;
            else
               return False;
            end if;
         end;
      end loop;

      Line := Grid_Line
        (Number => (if Span and then Number = 0 then 1 else Number),
         Name   => (if Name = 0 then ""
                    else Text (Tokens (Name).First .. Tokens (Name).Last)),
         Span   => Span);
      return True;
   end Parse_Grid_Line;

   --  A <custom-ident> alone, which a shorthand copies to the end line.
   function Is_Name_Alone (Line : Grid_Line_Value) return Boolean is
     (Line.Name /= No_CSS_Text and then Line.Number = 0 and then not Line.Span);

   type Line_Choice is array (Grid_Line_Edge) of Boolean;
   type Line_Values is array (Grid_Line_Edge) of Grid_Line_Value;

   --  The lines a placement declaration sets: one longhand's, the
   --  two of grid-row or grid-column, or grid-area's four, completed
   --  as CSS Grid 8.4 says. False where the grammar rejects Value.
   function Parse_Placement
     (Edges : Line_Choice;
      Value : String;
      Lines : out Line_Values) return Boolean
   is
      Wanted : Natural := 0;
      --  The values between slashes, in grid-area's order over the
      --  edges asked for.
      Order  : array (1 .. 4) of Grid_Line_Edge;
      Read   : Natural := 0;
      Start  : Positive := Value'First;
      Got    : array (Grid_Line_Edge) of Boolean := [others => False];
   begin
      Lines := [others => Auto_Grid_Line];
      for E in Grid_Line_Edge loop
         if Edges (E) then
            Wanted := Wanted + 1;
            Order (Wanted) := E;
         end if;
      end loop;
      for K in Value'First .. Value'Last + 1 loop
         if K > Value'Last or else Value (K) = '/' then
            Read := Read + 1;
            if Read > Wanted
              or else not Parse_Grid_Line (Value (Start .. K - 1), Lines (Order (Read)))
            then
               return False;
            end if;
            Got (Order (Read)) := True;
            Start := K + 1;
         end if;
      end loop;

      --  An omitted line copies a name alone from its partner, and is
      --  auto otherwise.
      if Edges (Column_Start_Line) and then Edges (Row_Start_Line)
        and then not Got (Column_Start_Line)
        and then Is_Name_Alone (Lines (Row_Start_Line))
      then
         Lines (Column_Start_Line) := Lines (Row_Start_Line);
      end if;
      for Pair in 1 .. 2 loop
         declare
            Start_Edge : constant Grid_Line_Edge :=
              (if Pair = 1 then Row_Start_Line else Column_Start_Line);
            End_Edge   : constant Grid_Line_Edge :=
              (if Pair = 1 then Row_End_Line else Column_End_Line);
         begin
            if Edges (End_Edge) and then not Got (End_Edge)
              and then Edges (Start_Edge)
              and then Is_Name_Alone (Lines (Start_Edge))
            then
               Lines (End_Edge) := Lines (Start_Edge);
            end if;
         end;
      end loop;
      return True;
   end Parse_Placement;

   function Parse_Length (Input : String; L : out Parsed_Length) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      Number : Unbounded_String := To_Unbounded_String (V);
      --  What the number is multiplied by: an absolute unit's px, and
      --  half an em for ex and ch.
      Scale    : Float := 1.0;
      Unitless : Boolean := False;
   begin
      if Adi.CSS_Calc.Is_Math_Function (V) then
         declare
            Expr : Length_Value;
         begin
            if not Adi.CSS_Calc.Parse (V, Expr) then
               return False;
            end if;
            L := (Amount => Expr.Amount, Unit => Expr.Unit);
            return True;
         end;
      elsif V = "0" then
         L := (Amount => 0.0, Unit => Px);
         return True;
      elsif Ends_With (V, "dp") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 2));
         L.Unit := Dip;
      elsif Ends_With (V, "dip") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 3));
         L.Unit := Dip;
      elsif Ends_With (V, "pix") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 3));
         L.Unit := Pix;
      elsif Ends_With (V, "px") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 2));
         L.Unit := Px;
      elsif Ends_With (V, "rem") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 3));
         L.Unit := Root_Em;
      elsif Ends_With (V, "em") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 2));
         L.Unit := Em;
      elsif Ends_With (V, "%") then
         Number := To_Unbounded_String (V (V'First .. V'Last - 1));
         L.Unit := Pct;
      elsif Ends_With (V, "ex") or else Ends_With (V, "ch") then
         --  Half an em, as browsers take them without a font's metrics.
         Number := To_Unbounded_String (V (V'First .. V'Last - 2));
         L.Unit := Em;
         Scale := 0.5;
      else
         --  The letters it ends in: an absolute unit, a viewport unit or
         --  none.
         declare
            First : Positive := V'Last + 1;
         begin
            while First > V'First and then V (First - 1) in 'a' .. 'z' loop
               First := First - 1;
            end loop;
            L.Unit := Px;
            if First > V'Last then
               Unitless := True;
            elsif Adi.CSS_Calc.Absolute_Unit (V (First .. V'Last), Scale)
              or else Adi.CSS_Calc.Viewport_Unit (V (First .. V'Last), L.Unit)
            then
               Number := To_Unbounded_String (V (V'First .. First - 1));
            end if;
         end;
      end if;

      if not Parse_Number (To_String (Number), L.Amount) then
         return False;
      end if;
      L.Amount := L.Amount * Scale;
      return L.Amount'Valid
        and then not (Unitless and then Refuse_Unitless and then L.Amount /= 0.0)
        and then not (Refuse_Negative and then L.Amount < 0.0);
   end Parse_Length;

   --  A declaration naming more text than a style value carries is
   --  dropped, and reported.
   function Fits_In_Style (Text : String) return Boolean is
   begin
      if Text'Length <= Max_CSS_Text_Length then
         return True;
      end if;

      Report
        ("css: a text value of" & Natural'Image (Text'Length)
         & " characters exceeds the" & Natural'Image (Max_CSS_Text_Length)
         & " a style carries; the declaration is dropped");
      return False;
   end Fits_In_Style;

   --  <family-name>#. A quoted name is a string; an unquoted one is a
   --  sequence of CSS identifiers, so a word opening with a digit wants
   --  quoting -- CSS Fonts spells that example "Hawaii 5-0". An
   --  identifier opens with a letter, an underscore, a hyphen, or a
   --  code point past ASCII, which is what -apple-system and a name
   --  written in its own script both need. tools/css_to_ada.py holds
   --  this same grammar, or a declaration one pipeline kept would be
   --  one the other dropped.
   function Is_Font_Family_List (Input : String) return Boolean is

      function Ident_Start (C : Character) return Boolean is
        (C in 'a' .. 'z' | 'A' .. 'Z' | '_'
         or else Character'Pos (C) >= 128);

      function Ident_Char (C : Character) return Boolean is
        (Ident_Start (C) or else C in '0' .. '9' | '-');

      --  A leading hyphen opens an identifier when a second one or an
      --  opening character follows it.
      function Is_Ident (T : String) return Boolean is
        (T'Length > 0
         and then (Ident_Start (T (T'First))
                   or else (T (T'First) = '-'
                            and then T'Length > 1
                            and then (Ident_Start (T (T'First + 1))
                                      or else T (T'First + 1) = '-')))
         and then (for all C of T => Ident_Char (C)));

      function CSS_Trimmed (S : String) return String is
         First : Positive := S'First;
         Last  : Natural  := S'Last;
      begin
         while First <= Last and then Is_CSS_Space (S (First)) loop
            First := First + 1;
         end loop;
         while Last >= First and then Is_CSS_Space (S (Last)) loop
            Last := Last - 1;
         end loop;
         return (if First > Last then "" else S (First .. Last));
      end CSS_Trimmed;

      function Name_Is_Read (Name : String) return Boolean is
         N : constant String := CSS_Trimmed (Name);
      begin
         if N'Length = 0 then
            return False;
         end if;

         if N (N'First) in '"' | ''' then
            --  The quote stands at the ends and nowhere between them.
            return N'Length >= 2
              and then N (N'Last) = N (N'First)
              and then (for all I in N'First + 1 .. N'Last - 1 =>
                          N (I) /= N (N'First));
         end if;

         declare
            First : Natural := N'First;
         begin
            for I in N'Range loop
               if Is_CSS_Space (N (I)) then
                  if I > First
                    and then not Is_Ident (N (First .. I - 1))
                  then
                     return False;
                  end if;
                  First := I + 1;
               end if;
            end loop;
            return First <= N'Last and then Is_Ident (N (First .. N'Last));
         end;
      end Name_Is_Read;

      Quote    : Character := ' ';
      In_Quote : Boolean := False;
      First    : Natural := Input'First;
   begin
      for I in Input'Range loop
         if In_Quote then
            if Input (I) = Quote then
               In_Quote := False;
            end if;
         elsif Input (I) in '"' | ''' then
            In_Quote := True;
            Quote := Input (I);
         elsif Input (I) = ',' then
            if not Name_Is_Read (Input (First .. I - 1)) then
               return False;
            end if;
            First := I + 1;
         end if;
      end loop;

      return Name_Is_Read (Input (First .. Input'Last));
   end Is_Font_Family_List;

   function Parse_Quoted_String
     (Input    : String;
      Out_Text : out Unbounded_String) return Boolean
   is
      V : constant String := Trimmed (Input);
   begin
      Out_Text := Null_Unbounded_String;

      if V'Length < 2 then
         return False;
      end if;

      if not
        ((V (V'First) = '"' and then V (V'Last) = '"')
         or else
         (V (V'First) = ''' and then V (V'Last) = '''))
      then
         return False;
      end if;

      if V'Length = 2 then
         Out_Text := Null_Unbounded_String;
      else
         Out_Text := To_Unbounded_String (V (V'First + 1 .. V'Last - 1));
      end if;

      return True;
   end Parse_Quoted_String;

   --  content: none, normal, or strings, joined, their escapes decoded
   --  to UTF-8. attr(), counters, quotes and images are refused.
   function Parse_Content_Value
     (Input     : String;
      Out_Value : out Content_Value) return Boolean
   is
      V    : constant String := Trimmed (Input);
      LV   : constant String := Lower (V);
      Text : Unbounded_String;
      I    : Natural := V'First;
      Any  : Boolean := False;

      function Hex (C : Character) return Integer is
        (case C is
            when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
            when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
            when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
            when others     => -1);
   begin
      Out_Value := Default_Content;
      if LV = "none" then
         Out_Value := (Kind => Content_None, others => <>);
         return True;
      elsif LV = "normal" then
         return True;
      end if;

      loop
         while I <= V'Last and then Is_Whitespace (V (I)) loop
            I := I + 1;
         end loop;
         exit when I > V'Last;
         if V (I) /= '"' and then V (I) /= ''' then
            return False;
         end if;
         declare
            Quote : constant Character := V (I);
         begin
            I := I + 1;
            loop
               if I > V'Last then
                  return False;
               elsif V (I) = Quote then
                  I := I + 1;
                  exit;
               elsif V (I) = '\' then
                  I := I + 1;
                  if I > V'Last then
                     return False;
                  elsif Hex (V (I)) >= 0 then
                     declare
                        Code  : Natural := 0;
                        Count : Natural := 0;
                     begin
                        while I <= V'Last and then Count < 6 and then Hex (V (I)) >= 0 loop
                           Code := Code * 16 + Hex (V (I));
                           Count := Count + 1;
                           I := I + 1;
                        end loop;
                        Append (Text, UTF8.Encode
                          (if Code in 1 .. 16#D7FF# | 16#E000# .. 16#10FFFF# then Code else 16#FFFD#));
                        --  One white space ends the escape, a CR LF
                        --  pair being one.
                        if I < V'Last and then V (I) = ASCII.CR and then V (I + 1) = ASCII.LF then
                           I := I + 2;
                        elsif I <= V'Last and then Is_Whitespace (V (I)) then
                           I := I + 1;
                        end if;
                     end;
                  elsif V (I) in ASCII.LF | ASCII.CR | ASCII.FF then
                     --  An escaped newline continues the string.
                     if V (I) = ASCII.CR and then I < V'Last and then V (I + 1) = ASCII.LF then
                        I := I + 1;
                     end if;
                     I := I + 1;
                  else
                     Append (Text, V (I));
                     I := I + 1;
                  end if;
               elsif V (I) in ASCII.LF | ASCII.CR | ASCII.FF then
                  --  A newline unescaped ends a string badly.
                  return False;
               else
                  Append (Text, V (I));
                  I := I + 1;
               end if;
            end loop;
         end;
         Any := True;
      end loop;

      if not Any or else not Fits_In_Style (To_String (Text)) then
         return False;
      end if;
      Out_Value := (Kind => Content_Text, Text => Intern_Text (To_String (Text)));
      return True;
   end Parse_Content_Value;

   function Parse_URL_Function
     (Input   : String;
      Out_URI : out Unbounded_String) return Boolean
   is
      V : constant String := Trimmed (Input);
   begin
      Out_URI := Null_Unbounded_String;

      if V'Length < 5 then
         return False;
      end if;

      if Lower (V (V'First .. V'First + 3)) /= "url(" or else V (V'Last) /= ')' then
         return False;
      end if;

      if V'Length = 5 then
         return False;
      end if;

      declare
         Inner : constant String := Trimmed (V (V'First + 4 .. V'Last - 1));
      begin
         if Inner'Length = 0 then
            return False;
         end if;

         if Inner'Length >= 2
           and then
             ((Inner (Inner'First) = '"' and then Inner (Inner'Last) = '"')
              or else
              (Inner (Inner'First) = ''' and then Inner (Inner'Last) = '''))
         then
            if Inner'Length = 2 then
               Out_URI := Null_Unbounded_String;
            else
               Out_URI := To_Unbounded_String (Inner (Inner'First + 1 .. Inner'Last - 1));
            end if;
         else
            Out_URI := To_Unbounded_String (Inner);
         end if;
      end;

      return Length (Out_URI) > 0
        and then Fits_In_Style (To_String (Out_URI));
   end Parse_URL_Function;

   function Parse_List_Style_Type_Value
     (Input    : String;
      Out_Type : out List_Style_Type_Value) return Boolean
   is
      V : constant String := Lower (Trimmed (Input));
      S : Unbounded_String;
   begin
      if V = "none" then
         Out_Type := (Kind => List_Style_None);
         return True;
      elsif V = "disc" then
         Out_Type := (Kind => List_Style_Disc);
         return True;
      elsif V = "circle" then
         Out_Type := (Kind => List_Style_Circle);
         return True;
      elsif V = "square" then
         Out_Type := (Kind => List_Style_Square);
         return True;
      elsif V = "decimal" then
         Out_Type := (Kind => List_Style_Decimal);
         return True;
      elsif Parse_Quoted_String (Trimmed (Input), S) then
         if not Fits_In_Style (To_String (S)) then
            return False;
         end if;
         Out_Type := List_String (To_String (S));
         return True;
      end if;

      return False;
   end Parse_List_Style_Type_Value;

   function Parse_List_Style_Position_Value
     (Input        : String;
      Out_Position : out List_Style_Position_Value) return Boolean
   is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "outside" then
         Out_Position := List_Outside;
         return True;
      elsif V = "inside" then
         Out_Position := List_Inside;
         return True;
      end if;

      return False;
   end Parse_List_Style_Position_Value;

   --  Apart: "/" is a token of its own, and one ends at the ")" that
   --  closes it, as CSS has them with no space written.
   procedure Split_Whitespace_Tokens
     (Input      : String;
      Out_Tokens : in out Token_Vectors.Vector;
      Apart      : Boolean := False)
   is
      Token_Start : Integer := Input'First;
      In_Quote    : Character := ASCII.NUL;
      Paren_Depth : Natural := 0;

      --  The token up to Last, the next one starting at Next.
      procedure Take (Last : Integer; Next : Integer) is
         Tok : constant String := Trimmed (Input (Token_Start .. Last));
      begin
         if Tok'Length > 0 then
            Out_Tokens.Append (To_Unbounded_String (Tok));
         end if;
         Token_Start := Next;
      end Take;
   begin
      Out_Tokens.Clear;

      for I in Input'Range loop
         if In_Quote /= ASCII.NUL then
            if Input (I) = In_Quote then
               In_Quote := ASCII.NUL;
            end if;
         elsif Input (I) = '"' or else Input (I) = ''' then
            In_Quote := Input (I);
         elsif Input (I) = '(' then
            Paren_Depth := Paren_Depth + 1;
         elsif Input (I) = ')' then
            if Paren_Depth > 0 then
               Paren_Depth := Paren_Depth - 1;
            end if;
            if Apart and then Paren_Depth = 0 then
               Take (I, I + 1);
            end if;
         elsif Paren_Depth = 0 and then Is_Whitespace (Input (I)) then
            Take (I - 1, I + 1);
         elsif Paren_Depth = 0 and then Apart and then Input (I) = '/' then
            Take (I - 1, I);
            Take (I, I + 1);
         end if;
      end loop;
      Take (Input'Last, Input'Last);
   end Split_Whitespace_Tokens;

   --  Split on commas at paren-depth 0 (so rgb(r,g,b) is not split).
   --  An empty part is skipped, but with Empty_Parts, where a list with
   --  one is invalid.
   procedure Split_Comma_Tokens
     (Input       : String;
      Out_Tokens  : in out Token_Vectors.Vector;
      Empty_Parts : Boolean := False)
   is
      Token_Start : Integer := Input'First;
      Paren_Depth : Natural := 0;

      procedure Take (Last : Integer) is
         Tok : constant String := Trimmed (Input (Token_Start .. Last));
      begin
         if Tok'Length > 0 or else Empty_Parts then
            Out_Tokens.Append (To_Unbounded_String (Tok));
         end if;
      end Take;
   begin
      Out_Tokens.Clear;

      for I in Input'Range loop
         if Input (I) = '(' then
            Paren_Depth := Paren_Depth + 1;
         elsif Input (I) = ')' then
            if Paren_Depth > 0 then
               Paren_Depth := Paren_Depth - 1;
            end if;
         elsif Input (I) = ',' and then Paren_Depth = 0 then
            Take (I - 1);
            Token_Start := I + 1;
         end if;
      end loop;
      Take (Input'Last);
   end Split_Comma_Tokens;

   function Parse_List_Style_Shorthand
     (Input        : String;
      Out_Type     : out List_Style_Type_Value;
      Out_Image    : out List_Style_Image_Value;
      Out_Position : out List_Style_Position_Value;
      Has_Type     : out Boolean;
      Has_Image    : out Boolean;
      Has_Position : out Boolean) return Boolean
   is
      Tokens : Token_Vectors.Vector;
   begin
      Has_Type := False;
      Has_Image := False;
      Has_Position := False;

      Out_Type := Default_List_Style_Type;
      Out_Image := No_List_Image;
      Out_Position := Default_List_Style_Position;

      Split_Whitespace_Tokens (Input, Tokens);

      for T of Tokens loop
         declare
            Tok     : constant String := To_String (T);
            Tok_Low : constant String := Lower (Tok);
            URI     : Unbounded_String;
            Typ     : List_Style_Type_Value;
            Pos     : List_Style_Position_Value;
         begin
            if Parse_List_Style_Position_Value (Tok, Pos) then
               Out_Position := Pos;
               Has_Position := True;
            elsif Tok_Low = "none" then
               if not Has_Type and then not Has_Image then
                  Out_Type := (Kind => List_Style_None);
                  Out_Image := No_List_Image;
                  Has_Type := True;
                  Has_Image := True;
               elsif not Has_Type then
                  Out_Type := (Kind => List_Style_None);
                  Has_Type := True;
               elsif not Has_Image then
                  Out_Image := No_List_Image;
                  Has_Image := True;
               end if;
            elsif Parse_URL_Function (Tok, URI) then
               Out_Image := List_Image (To_String (URI));
               Has_Image := True;
            elsif Parse_List_Style_Type_Value (Tok, Typ) then
               Out_Type := Typ;
               Has_Type := True;
            else
               --  One token the grammar cannot read costs the
               --  declaration, which is where tools/css_to_ada.py stops.
               return False;
            end if;
         end;
      end loop;

      return Has_Type or else Has_Image or else Has_Position;
   end Parse_List_Style_Shorthand;

   function To_Length (L : Parsed_Length) return Length_Value;

   function Parse_Object_Position_Value
     (Input    : String;
      Out_Pos  : out Object_Position_Value) return Boolean
   is
      Tokens : Token_Vectors.Vector;
      H      : Object_Position_Keyword := Pos_Center;
      V      : Object_Position_Keyword := Pos_Center;
      Has_H  : Boolean := False;
      Has_V  : Boolean := False;
      LX, LY : Parsed_Length;
   begin
      Out_Pos := Default_Object_Position;
      Split_Whitespace_Tokens (Input, Tokens);

      if Tokens.Length = 0 then
         return False;
      end if;

      if Tokens.Length = 1 then
         declare
            Tok1 : constant String := Lower (Trimmed (To_String (Tokens (1))));
         begin
            if Tok1 = "left" then
               Out_Pos := Object_Position (Pos_Left, Pos_Center);
               return True;
            elsif Tok1 = "right" then
               Out_Pos := Object_Position (Pos_Right, Pos_Center);
               return True;
            elsif Tok1 = "top" then
               Out_Pos := Object_Position (Pos_Center, Pos_Top);
               return True;
            elsif Tok1 = "bottom" then
               Out_Pos := Object_Position (Pos_Center, Pos_Bottom);
               return True;
            elsif Tok1 = "center" then
               Out_Pos := Object_Position (Pos_Center, Pos_Center);
               return True;
            elsif Parse_Length (Tok1, LX) then
               Out_Pos := Object_Position (To_Length (LX), Pct (50.0));
               return True;
            end if;
         end;
         return False;
      end if;

      if Tokens.Length /= 2 then
         return False;
      end if;

      declare
         Tok1 : constant String := Lower (Trimmed (To_String (Tokens (1))));
         Tok2 : constant String := Lower (Trimmed (To_String (Tokens (2))));
      begin
         if Parse_Length (Tok1, LX) and then Parse_Length (Tok2, LY) then
            Out_Pos := Object_Position (To_Length (LX), To_Length (LY));
            return True;
         end if;
      end;

      for Tok of Tokens loop
         declare
            T : constant String := Lower (Trimmed (To_String (Tok)));
         begin
            if T = "left" then
               if Has_H then
                  return False;
               end if;
               H := Pos_Left;
               Has_H := True;
            elsif T = "right" then
               if Has_H then
                  return False;
               end if;
               H := Pos_Right;
               Has_H := True;
            elsif T = "top" then
               if Has_V then
                  return False;
               end if;
               V := Pos_Top;
               Has_V := True;
            elsif T = "bottom" then
               if Has_V then
                  return False;
               end if;
               V := Pos_Bottom;
               Has_V := True;
            elsif T = "center" then
               if not Has_H then
                  H := Pos_Center;
                  Has_H := True;
               elsif not Has_V then
                  V := Pos_Center;
                  Has_V := True;
               else
                  return False;
               end if;
            else
               return False;
            end if;
         end;
      end loop;

      Out_Pos := Object_Position (H, V);
      return True;
   end Parse_Object_Position_Value;

   function To_Length (L : Parsed_Length) return Length_Value is
   begin
      case L.Unit is
         when Px      => return Px (L.Amount);
         when Pix     => return Pix (L.Amount);
         when Dip     => return Dip (L.Amount);
         when Em      => return Em (L.Amount);
         when Root_Em => return Root_Em (L.Amount);
         when Pct     => return Pct (L.Amount);
         when Vw      => return Vw (L.Amount);
         when Vh      => return Vh (L.Amount);
         when Vmin    => return Vmin (L.Amount);
         when Vmax    => return Vmax (L.Amount);
         when Calc    => return (Amount => L.Amount, Unit => Calc);
      end case;
   end To_Length;

   --  The <color> grammar: Adi.CSS_Color.
   function Parse_Color (Input : String; Out_Color : out Color_Value) return Boolean is
     (Adi.CSS_Color.Parse (Input, Out_Color));

   -------------------------------------------------
   --  SVG painting values
   -------------------------------------------------

   --  <paint> = none | <color> | <url> [none | <color>]? | context-fill
   --  | context-stroke (SVG 2 §13.2). `inherit` is a CSS-wide keyword,
   --  not a <color>, so it is no fallback.
   function Parse_Paint (Input : String; Id : out Paint_Id) return Boolean
   with No_Inline;

   --  <alpha-value>: a number, or a percentage of one, clamped to [0, 1]
   --  (SVG 2 §13.4.3, CSS Color 4).
   function Parse_Alpha (Input : String; A : out Opacity_Value) return Boolean;

   --  <length-percentage> | <number> (SVG 2 §13.5.3): a number is a
   --  length in px, one user unit, which Parse_Length reads it as.
   --  Non_Negative refuses a value below zero; a calc() is left to the
   --  renderer.
   function Parse_SVG_Length
     (Input        : String;
      L            : out Length_Value;
      Non_Negative : Boolean) return Boolean;

   --  none | [ [ <length-percentage> | <number> ]+ ]# (SVG 2 §13.5.6):
   --  values separated by white space and commas, a comma standing
   --  between two values. A negative value, or more than
   --  Max_Dash_Array_Length values, makes it invalid.
   function Parse_Dash_Array
     (Input : String; Id : out Dash_Array_Id) return Boolean
   with No_Inline;

   --  border-spacing: one or two lengths, no percentage (CSS 2.1 17.6.1).
   function Parse_Spacing (Input : String; Id : out Dash_Array_Id) return Boolean
   with No_Inline;

   function Parse_Paint (Input : String; Id : out Paint_Id) return Boolean is
      V  : constant String := Trimmed (Input);
      LV : constant String := Lower (V);
      C  : Color_Value;

      function Paint_Color (Text : String) return Boolean is
        (Parse_Color (Text, C)
         and then not (C.Kind = Named and then C.Name = Inherit));
   begin
      Id := No_Paint;

      if LV = "none" then
         return True;
      elsif LV = "context-fill" then
         Id := Context_Fill_Paint;
         return True;
      elsif LV = "context-stroke" then
         Id := Context_Stroke_Paint;
         return True;
      elsif LV'Length > 4 and then LV (LV'First .. LV'First + 3) = "url(" then
         declare
            --  The url() ends at the first `)` outside a quoted string.
            Close : Natural := 0;
            Quote : Character := ' ';
            I     : Positive := V'First + 4;
            URI   : Unbounded_String;
         begin
            while I <= V'Last loop
               if Quote /= ' ' then
                  if V (I) = '\' then
                     I := I + 1;
                  elsif V (I) = Quote then
                     Quote := ' ';
                  end if;
               elsif V (I) in '"' | ''' then
                  Quote := V (I);
               elsif V (I) = ')' then
                  Close := I;
                  exit;
               end if;
               I := I + 1;
            end loop;

            if Close = 0
              or else not Parse_URL_Function (V (V'First .. Close), URI)
            then
               return False;
            end if;

            declare
               Rest : constant String := Trimmed (V (Close + 1 .. V'Last));
            begin
               if Rest'Length = 0 then
                  Id := Paint_URL (To_String (URI));
               elsif Lower (Rest) = "none" then
                  Id := Paint_URL (To_String (URI), Fallback_None);
               elsif Paint_Color (Rest) then
                  Id := Paint_URL (To_String (URI), Fallback_Color, C);
               else
                  return False;
               end if;
               return True;
            end;
         end;
      elsif Paint_Color (V) then
         Id := Paint (C);
         return True;
      end if;
      return False;
   end Parse_Paint;

   function Parse_Alpha (Input : String; A : out Opacity_Value) return Boolean is
      V : constant String := Trimmed (Input);
      F : Float;
   begin
      A := Opacity_Opaque;
      if V'Length > 1 and then V (V'Last) = '%' then
         if Is_Whitespace (V (V'Last - 1))
           or else not Parse_Number (V (V'First .. V'Last - 1), F)
         then
            return False;
         end if;
         F := F / 100.0;
      elsif not Number_Value (V, F) then
         return False;
      end if;
      A := Opacity_Value (Float'Max (0.0, Float'Min (1.0, F)));
      return True;
   end Parse_Alpha;

   function Parse_SVG_Length
     (Input        : String;
      L            : out Length_Value;
      Non_Negative : Boolean) return Boolean
   is
      P : Parsed_Length;
      F : Float;
   begin
      L := Zero_Length;
      if Number_Value (Input, F, Least => (if Non_Negative then 0.0 else Float'First)) then
         L := Px (F);
         return True;
      elsif not Parse_Length (Input, P)
        or else (Non_Negative and then P.Unit /= Calc and then P.Amount < 0.0)
      then
         return False;
      end if;
      L := To_Length (P);
      return True;
   end Parse_SVG_Length;

   function Parse_Dash_Array
     (Input : String; Id : out Dash_Array_Id) return Boolean
   is
      V       : constant String := Trimmed (Input);
      Lengths : Dash_Lengths (1 .. Max_Dash_Array_Length);
      Count   : Natural := 0;
      --  A comma read since the last value: the next thing must be one.
      Comma   : Boolean := False;
      I       : Positive := V'First;
   begin
      Id := No_Dashes;
      if Lower (V) = "none" then
         return True;
      end if;

      while I <= V'Last loop
         if Is_Whitespace (V (I)) then
            I := I + 1;
         elsif V (I) = ',' then
            if Count = 0 or else Comma then
               return False;
            end if;
            Comma := True;
            I := I + 1;
         else
            declare
               First : constant Positive := I;
               Depth : Natural := 0;
            begin
               while I <= V'Last
                 and then (Depth > 0
                           or else not (Is_Whitespace (V (I))
                                        or else V (I) = ','))
               loop
                  if V (I) = '(' then
                     Depth := Depth + 1;
                  elsif V (I) = ')' and then Depth > 0 then
                     Depth := Depth - 1;
                  end if;
                  I := I + 1;
               end loop;

               if Count = Max_Dash_Array_Length then
                  Report
                    ("css: a stroke-dasharray of more than"
                     & Natural'Image (Max_Dash_Array_Length)
                     & " values is dropped");
                  return False;
               end if;
               Count := Count + 1;
               if not Parse_SVG_Length
                 (V (First .. I - 1), Lengths (Count), Non_Negative => True)
               then
                  return False;
               end if;
               Comma := False;
            end;
         end if;
      end loop;

      if Count = 0 or else Comma then
         return False;
      end if;
      Id := Dashes (Lengths (1 .. Count));
      return True;
   end Parse_Dash_Array;

   function Parse_Spacing (Input : String; Id : out Dash_Array_Id) return Boolean is
      Tokens  : Token_Vectors.Vector;
      P       : Parsed_Length;
      Lengths : Dash_Lengths (1 .. 2);
      Count   : Natural := 0;
   begin
      Id := No_Dashes;
      Split_Whitespace_Tokens (Input, Tokens);
      if Natural (Tokens.Length) not in Lengths'Range then
         return False;
      end if;
      for T of Tokens loop
         if not Parse_Length (To_String (T), P)
           or else Adi.CSS_Calc.Has_Percent (To_Length (P))
         then
            return False;
         end if;
         Count := Count + 1;
         Lengths (Count) := To_Length (P);
      end loop;
      Id := Dashes (Lengths (1 .. (if Lengths (1) = Lengths (Count) then 1 else Count)));
      return True;
   end Parse_Spacing;

   function Parse_Linear_Gradient
     (Input   : String;
      Out_Val : out Background_Image_Value) return Boolean
   is
      V      : constant String := Trimmed (Input);
      LV     : constant String := Lower (V);
      Prefix : constant String := "linear-gradient(";
      Tokens : Token_Vectors.Vector;
      Angle  : Float := 180.0;
      Start  : Positive;
      Stop_Count : Natural := 0;
      Stops  : Gradient_Stop_Array;
      Color_Val : Color_Value;
      F      : Float;
   begin
      Out_Val := (Kind => No_Image);

      if LV'Length <= Prefix'Length + 1 then
         return False;
      end if;
      if LV (LV'First .. LV'First + Prefix'Length - 1) /= Prefix then
         return False;
      end if;
      if V (V'Last) /= ')' then
         return False;
      end if;

      Split_Comma_Tokens (V (V'First + Prefix'Length .. V'Last - 1), Tokens);

      if Natural (Tokens.Length) < 2 then
         return False;
      end if;

      Start := 1;
      declare
         First_Tok : constant String := To_String (Tokens (1));
         FTL       : constant String := Lower (First_Tok);
      begin
         if FTL = "to top" then
            Angle := 0.0;   Start := 2;
         elsif FTL = "to right" then
            Angle := 90.0;  Start := 2;
         elsif FTL = "to bottom" then
            Angle := 180.0; Start := 2;
         elsif FTL = "to left" then
            Angle := 270.0; Start := 2;
         elsif FTL = "to top right" or else FTL = "to right top" then
            Angle := 45.0;  Start := 2;
         elsif FTL = "to bottom right" or else FTL = "to right bottom" then
            Angle := 135.0; Start := 2;
         elsif FTL = "to bottom left" or else FTL = "to left bottom" then
            Angle := 225.0; Start := 2;
         elsif FTL = "to top left" or else FTL = "to left top" then
            Angle := 315.0; Start := 2;
         elsif Parse_Angle (FTL, F) then
            Angle := F;     Start := 2;
         end if;
         --  Otherwise Start stays 1 (first token treated as a color stop)
      end;

      if Natural (Tokens.Length) - (Start - 1) < 2 then
         return False;
      end if;

      for I in Start .. Natural (Tokens.Last_Index) loop
         exit when Stop_Count >= Max_Gradient_Stops;
         declare
            Tok        : constant String := To_String (Tokens (I));
            Last_Space : Integer         := 0;
         begin
            --  Find last space to detect optional position suffix
            for J in reverse Tok'Range loop
               if Tok (J) = ' ' then
                  Last_Space := J;
                  exit;
               end if;
            end loop;

            Stop_Count := Stop_Count + 1;
            if Last_Space > 0 then
               declare
                  Color_Part : constant String :=
                     Tok (Tok'First .. Last_Space - 1);
                  Pos_Part   : constant String :=
                     Tok (Last_Space + 1 .. Tok'Last);
               begin
                  if Pos_Part'Length >= 2
                    and then Pos_Part (Pos_Part'Last) = '%'
                    and then Parse_Number
                      (Pos_Part (Pos_Part'First .. Pos_Part'Last - 1), F)
                    and then Parse_Color (Color_Part, Color_Val)
                  then
                     Stops (Stop_Count) :=
                        Gradient_Stop_At (Color_Val, F / 100.0);
                  elsif Parse_Color (Tok, Color_Val) then
                     Stops (Stop_Count) := Gradient_Stop_Auto (Color_Val);
                  else
                     return False;
                  end if;
               end;
            elsif Parse_Color (Tok, Color_Val) then
               Stops (Stop_Count) := Gradient_Stop_Auto (Color_Val);
            else
               return False;
            end if;
         end;
      end loop;

      if Stop_Count < 2 then
         return False;
      end if;

      Out_Val := Linear_Gradient (Angle, Stops, Stop_Count);
      return True;
   end Parse_Linear_Gradient;

   function Is_Layer_Size (T : String) return Boolean is
      L : Parsed_Length;
   begin
      return T in "auto" | "contain" | "cover" or else Parse_Length (T, L);
   end Is_Layer_Size;

   --  mask-size and one layer of background-size: auto, contain, cover,
   --  or one or two of a length and auto. A negative length is refused
   --  whatever the property the declaration is of.
   function Parse_Layer_Size (Text : String; Size : out Mask_Size_Value) return Boolean is
      Tokens : Token_Vectors.Vector;

      function Side (Tok : String; L : out Length_Value; Auto : out Boolean) return Boolean is
         P : Parsed_Length;
      begin
         L := Zero_Length;
         Auto := Lower (Tok) = "auto";
         if Auto then
            return True;
         elsif not Parse_Length (Tok, P) or else (P.Amount < 0.0 and then not Adi.CSS_Calc.Is_Math_Function (Tok))
         then
            return False;
         end if;
         L := To_Length (P);
         return True;
      end Side;

      LT : constant String := Lower (Trimmed (Text));
   begin
      Size := Default_Mask_Size;
      Split_Whitespace_Tokens (Text, Tokens);
      if LT in "auto" | "contain" | "cover" then
         Size.Kind := (if LT = "contain" then Mask_Contain
                       elsif LT = "cover" then Mask_Cover else Mask_Auto);
         return True;
      end if;
      Size.Kind := Mask_Lengths;
      return Natural (Tokens.Length) in 1 .. 2
        and then Side (To_String (Tokens (1)), Size.Width, Size.Auto_Width)
        and then (Tokens.Length = 1
                  or else Side (To_String (Tokens (2)), Size.Height, Size.Auto_Height));
   end Parse_Layer_Size;

   function Is_Horizontal (T : String) return Boolean is (T in "left" | "right");
   function Is_Vertical (T : String) return Boolean is (T in "top" | "bottom");

   function Is_Layer_Position (T : String) return Boolean is
      L : Parsed_Length;
   begin
      return Is_Horizontal (T) or else Is_Vertical (T) or else T = "center"
        or else Parse_Length (T, L);
   end Is_Layer_Position;

   --  mask-position and one layer of background-position (CSS Backgrounds
   --  3 3.6): one to four of a side, center and a length, a side's
   --  offset after it. Each axis is the length it comes to, a side's as
   --  a percentage.
   function Parse_Layer_Position
     (Text : String; Position : out Object_Position_Value) return Boolean
   is
      Tokens       : Token_Vectors.Vector;
      X, Y         : Length_Value := Pct (50.0);
      Has_X, Has_Y : Boolean := False;
      --  The axes named, by center too.
      Named        : Natural := 0;
      I            : Positive := 1;
      L            : Parsed_Length;

      function Offset_At (K : Positive) return Boolean is
        (K <= Tokens.Last_Index and then Parse_Length (To_String (Tokens (K)), L));

      --  How far from the start a side is, L off it when Off.
      function Side (At_End, Off : Boolean) return Length_Value is
         use Adi.CSS_Calc;
      begin
         return (if not Off then Pct (if At_End then 100.0 else 0.0)
                 elsif not At_End then To_Length (L)
                 elsif L.Unit = Pct then Pct (100.0 - L.Amount)
                 else Calc (+Pct (100.0) - (+To_Length (L))));
      end Side;
   begin
      Position := Default_Mask_Position;
      Split_Whitespace_Tokens (Text, Tokens);
      if Natural (Tokens.Length) not in 1 .. 4 then
         return False;
      end if;
      while I <= Tokens.Last_Index loop
         declare
            T   : constant String := Lower (To_String (Tokens (I)));
            Off : constant Boolean :=
              Tokens.Length > 2 and then T /= "center" and then Offset_At (I + 1);
         begin
            if Is_Horizontal (T) and then not Has_X then
               X := Side (T = "right", Off);
               Has_X := True;
            elsif Is_Vertical (T) and then not Has_Y then
               Y := Side (T = "bottom", Off);
               Has_Y := True;
            elsif Tokens.Length <= 2 and then not (if I = 1 then Has_X else Has_Y)
              and then Offset_At (I)
            then
               --  Of one or two values, x and then y.
               if I = 1 then
                  X := To_Length (L);
                  Has_X := True;
               else
                  Y := To_Length (L);
                  Has_Y := True;
               end if;
            elsif T /= "center" then
               return False;
            end if;
            Named := Named + 1;
            I := I + (if Off then 2 else 1);
         end;
      end loop;
      Position := Object_Position (X, Y);
      return Named <= 2;
   end Parse_Layer_Position;

   --  Tok as a length of the zero a move in depth has to be here.
   function Is_No_Depth (Tok : String) return Boolean is
      Z : Parsed_Length;
   begin
      return Parse_Length (Tok, Z) and then Z.Unit not in Pct | Calc and then Z.Amount = 0.0;
   end Is_No_Depth;

   --  X, and Y and Z when there, as `translate` and translate3d() take
   --  them (CSS Transforms 2).
   function Parse_Move
     (Parts : Token_Vectors.Vector; Move : out Object_Position_Value) return Boolean
   is
      X, Y : Parsed_Length;
   begin
      Move := Object_Position (Zero_Length, Zero_Length);
      if Natural (Parts.Length) not in 1 .. 3
        or else not Parse_Length (To_String (Parts (1)), X)
        or else (Parts.Length > 1 and then not Parse_Length (To_String (Parts (2)), Y))
        or else (Parts.Length > 2 and then not Is_No_Depth (To_String (Parts (3))))
      then
         return False;
      end if;
      Move := Object_Position
        (To_Length (X), (if Parts.Length > 1 then To_Length (Y) else Zero_Length));
      return True;
   end Parse_Move;

   --  Whether Name (Args) draws nothing: a turn or skew of no angle, a
   --  scale of one.
   function Is_Still (Name : String; Args : Token_Vectors.Vector) return Boolean is
      type Still_Function is record
         Name  : String (1 .. 7);
         Most  : Positive;
         Value : Float;
      end record;
      Still : constant array (Positive range <>) of Still_Function :=
        [("rotate ", 1, 0.0), ("rotatex", 1, 0.0), ("rotatey", 1, 0.0), ("rotatez", 1, 0.0),
         ("skew   ", 2, 0.0), ("skewx  ", 1, 0.0), ("skewy  ", 1, 0.0),
         ("scale  ", 2, 1.0), ("scalex ", 1, 1.0), ("scaley ", 1, 1.0), ("scalez ", 1, 1.0)];

      function Is_Value (Arg : String; Value : Float) return Boolean is
         F : Float;
      begin
         return (Parse_Number (Arg, F) or else (Value = 0.0 and then Parse_Angle (Arg, F)))
           and then F = Value;
      end Is_Value;
   begin
      return (for some S of Still =>
                Trimmed (S.Name) = Name and then Natural (Args.Length) in 1 .. S.Most
                and then (for all A of Args => Is_Value (To_String (A), S.Value)));
   end Is_Still;

   --  A transform list of functions that move a box in its plane, their
   --  moves added up, and of ones that do nothing. Any other refuses
   --  the list: a transform not drawn is to be ignored whole (CSS
   --  Transforms 1, "Partial implementations").
   function Parse_Transform (Text : String; Move : out Object_Position_Value) return Boolean is
      use Adi.CSS_Calc;
      List : Token_Vectors.Vector;
      X, Y : Length_Value := Zero_Length;

      function Sum (A, B : Length_Value) return Length_Value is
        (if A = Zero_Length then B else Calc (+A + (+B)));

      function Add (Call : String) return Boolean is
         Open : constant Natural := Ada.Strings.Fixed.Index (Call, "(");
         Args : Token_Vectors.Vector;
         Step : Object_Position_Value;
         Down : Boolean;
      begin
         if Open = 0 or else Call (Call'Last) /= ')' then
            return False;
         end if;
         Split_Comma_Tokens (Call (Open + 1 .. Call'Last - 1), Args, Empty_Parts => True);
         declare
            Name  : constant String := Lower (Call (Call'First .. Open - 1));
            Count : constant Natural := Natural (Args.Length);
         begin
            if Is_Still (Name, Args) then
               return True;
            elsif Name = "translatez" then
               return Count = 1 and then Is_No_Depth (To_String (Args (1)));
            elsif not (if Name = "translate" then Count <= 2
                       elsif Name = "translate3d" then Count = 3
                       else Name in "translatex" | "translatey" and then Count = 1)
              or else not Parse_Move (Args, Step)
            then
               return False;
            end if;
            Down := Name = "translatey";
         end;
         if Down then
            Y := Sum (Y, Step.X_Offset);
         else
            X := Sum (X, Step.X_Offset);
            Y := Sum (Y, Step.Y_Offset);
         end if;
         return True;
      end Add;
   begin
      Move := Object_Position (Zero_Length, Zero_Length);
      Split_Whitespace_Tokens (Text, List, Apart => True);
      if List.Is_Empty or else (for some Call of List => not Add (To_String (Call))) then
         return False;
      end if;
      Move := Object_Position (X, Y);
      return True;
   exception
      --  Past what an expression or the table of them holds.
      when Constraint_Error => return False;
   end Parse_Transform;

   --  One layer of background-repeat; space and round are not laid out,
   --  and refused.
   function Parse_Layer_Repeat (Text : String; X, Y : out Boolean) return Boolean is
      Tokens : Token_Vectors.Vector;
      T      : constant String := Lower (Trimmed (Text));
   begin
      X := T in "repeat-x" | "repeat";
      Y := T in "repeat-y" | "repeat";
      if T in "repeat-x" | "repeat-y" | "repeat" | "no-repeat" then
         return True;
      end if;
      Split_Whitespace_Tokens (T, Tokens);
      if Tokens.Length /= 2
        or else (for some K of Tokens => To_String (K) not in "repeat" | "no-repeat")
      then
         return False;
      end if;
      X := To_String (Tokens (1)) = "repeat";
      Y := To_String (Tokens (2)) = "repeat";
      return True;
   end Parse_Layer_Repeat;

   --  One layer of background-image.
   function Parse_Layer_Image (Text : String; Image : out Background_Image_Value) return Boolean is
      URI : Unbounded_String;
   begin
      Image := No_Background_Image;
      if Lower (Trimmed (Text)) = "none" or else Parse_Linear_Gradient (Text, Image) then
         return True;
      elsif Parse_URL_Function (Text, URI) then
         Image := Background_Image_URL (To_String (URI));
         return True;
      end if;
      return False;
   end Parse_Layer_Image;

   --  One layer of the background shorthand (CSS Backgrounds 3 3.10);
   --  background-attachment, -origin and -clip values are read and not
   --  laid out. Has_Color: the layer names Color, which only the last
   --  may.
   function Parse_Background_Layer
     (Text      : String;
      Layer     : out Background_Layer;
      Color     : out Color_Value;
      Has_Color : out Boolean) return Boolean
   is
      Tokens : Token_Vectors.Vector;
      I      : Positive := 1;
      Has_Image, Has_Position, Has_Repeat, Has_Attachment : Boolean := False;
      Boxes  : Natural := 0;

      --  The tokens from I, Most of them at most, that Fits takes.
      function Run_Of
        (Most : Positive; Fits : not null access function (T : String) return Boolean)
         return String
      is
         Result : Unbounded_String;
         Taken  : Natural := 0;
      begin
         while Taken < Most and then I <= Tokens.Last_Index
           and then Fits (Lower (To_String (Tokens (I))))
         loop
            Append (Result, " ");
            Append (Result, Tokens (I));
            Taken := Taken + 1;
            I := I + 1;
         end loop;
         return To_String (Result);
      end Run_Of;

      function Is_Repeat (T : String) return Boolean is
        (T in "repeat" | "no-repeat" | "repeat-x" | "repeat-y");
   begin
      Layer := (others => <>);
      Color := C (Transparent);
      Has_Color := False;
      Split_Whitespace_Tokens (Text, Tokens, Apart => True);
      if Tokens.Is_Empty then
         return False;
      end if;

      while I <= Tokens.Last_Index loop
         declare
            Tok : constant String := To_String (Tokens (I));
            T   : constant String := Lower (Tok);
         begin
            if Is_Repeat (T) then
               if Has_Repeat
                 or else not Parse_Layer_Repeat
                               (Run_Of (2, Is_Repeat'Access), Layer.Repeat_X, Layer.Repeat_Y)
               then
                  return False;
               end if;
               Has_Repeat := True;
            elsif T in "scroll" | "fixed" | "local" and then not Has_Attachment then
               Has_Attachment := True;
               I := I + 1;
            elsif T in "border-box" | "padding-box" | "content-box" and then Boxes < 2 then
               Boxes := Boxes + 1;
               I := I + 1;
            elsif not Has_Position and then Is_Layer_Position (T) then
               if not Parse_Layer_Position (Run_Of (4, Is_Layer_Position'Access), Layer.Position) then
                  return False;
               end if;
               Has_Position := True;
               if I <= Tokens.Last_Index and then Tokens (I) = "/" then
                  I := I + 1;
                  if not Parse_Layer_Size (Run_Of (2, Is_Layer_Size'Access), Layer.Size) then
                     return False;
                  end if;
               end if;
            elsif not Has_Image and then Parse_Layer_Image (Tok, Layer.Image) then
               Has_Image := True;
               I := I + 1;
            elsif not Has_Color and then T /= "inherit" and then Parse_Color (Tok, Color) then
               Has_Color := True;
               I := I + 1;
            else
               return False;
            end if;
         end;
      end loop;
      return True;
   end Parse_Background_Layer;

   function Parse_Length_List (Input : String; Out_List : out Length_Vectors.Vector) return Boolean is
      I : Positive := Input'First;
   begin
      Out_List.Clear;
      while I <= Input'Last loop
         while I <= Input'Last and then Is_Whitespace (Input (I)) loop
            I := I + 1;
         end loop;
         exit when I > Input'Last;

         declare
            J : Natural := I;
            L : Parsed_Length;
            --  A function's parentheses hold its spaces.
            Depth : Natural := 0;
         begin
            while J <= Input'Last
              and then (Depth > 0 or else not Is_Whitespace (Input (J)))
            loop
               if Input (J) = '(' then
                  Depth := Depth + 1;
               elsif Input (J) = ')' and then Depth > 0 then
                  Depth := Depth - 1;
               end if;
               J := J + 1;
            end loop;

            if not Parse_Length (Input (I .. J - 1), L) then
               return False;
            end if;

            Out_List.Append (L);
            I := J + 1;
         end;
      end loop;

      return Out_List.Length > 0;
   end Parse_Length_List;

   function Parse_Box (Input : String; Out_Box : out CSS_Box_Value) return Boolean is
      L : Length_Vectors.Vector;
   begin
      if not Parse_Length_List (Input, L) then
         return False;
      end if;

      case Natural (L.Length) is
         when 1 => Out_Box := CSS_Box (To_Length (L (1)));
         when 2 => Out_Box := CSS_Box (To_Length (L (1)), To_Length (L (2)));
         when 3 => Out_Box := CSS_Box (To_Length (L (1)), To_Length (L (2)), To_Length (L (3)), To_Length (L (2)));
         when others => Out_Box := CSS_Box (To_Length (L (1)), To_Length (L (2)), To_Length (L (3)), To_Length (L (4)));
      end case;

      return True;
   end Parse_Box;

   --  Parse a margin shorthand value: 1-4 tokens, each a length or "auto".
   --  Out_Sides is set to the four sides [Top, Right, Bottom, Left].
   --  Returns False only if the value is entirely unparseable (e.g. empty or
   --  a token that is neither a length nor "auto").
   function Parse_Margin_Shorthand
     (Input    :     String;
      Out_Sides : out Opt_Margin_Sides) return Boolean
   is
      type Margin_Token_Kind is (Length_Token, Auto_Token);
      type Margin_Token is record
         Kind   : Margin_Token_Kind := Length_Token;
         Length : Parsed_Length;
      end record;

      Tokens : array (1 .. 4) of Margin_Token;
      Count  : Natural := 0;
      I      : Positive := Input'First;

      function Next_Token (T : out Margin_Token) return Boolean is
         J : Natural;
         V : Unbounded_String;
         L : Parsed_Length;
      begin
         while I <= Input'Last and then Is_Whitespace (Input (I)) loop
            I := I + 1;
         end loop;
         if I > Input'Last then
            return False;
         end if;
         J := I;
         declare
            --  A function's parentheses hold its spaces.
            Depth : Natural := 0;
         begin
            while J <= Input'Last
              and then (Depth > 0 or else not Is_Whitespace (Input (J)))
            loop
               if Input (J) = '(' then
                  Depth := Depth + 1;
               elsif Input (J) = ')' and then Depth > 0 then
                  Depth := Depth - 1;
               end if;
               J := J + 1;
            end loop;
         end;
         V := To_Unbounded_String (Lower (Input (I .. J - 1)));
         I := J + 1;
         if V = "auto" then
            T := (Kind => Auto_Token, Length => <>);
            return True;
         elsif Parse_Length (To_String (V), L) then
            T := (Kind => Length_Token, Length => L);
            return True;
         end if;
         return False;
      end Next_Token;

      function To_MV (T : Margin_Token) return Margin_Value is
        (if T.Kind = Auto_Token then Auto_Margin else Margin (To_Length (T.Length)));

      Tok : Margin_Token;
   begin
      while Count < 4 loop
         if not Next_Token (Tok) then
            exit;
         end if;
         Count := Count + 1;
         Tokens (Count) := Tok;
      end loop;

      if Count = 0 then
         return False;
      end if;

      case Count is
         when 1 =>
            Out_Sides := [others => Opt_Margin.Val (To_MV (Tokens (1)))];
         when 2 =>
            Out_Sides := [Top | Bottom => Opt_Margin.Val (To_MV (Tokens (1))),
                          Left | Right => Opt_Margin.Val (To_MV (Tokens (2)))];
         when 3 =>
            Out_Sides := [Top    => Opt_Margin.Val (To_MV (Tokens (1))),
                          Right  => Opt_Margin.Val (To_MV (Tokens (2))),
                          Bottom => Opt_Margin.Val (To_MV (Tokens (3))),
                          Left   => Opt_Margin.Val (To_MV (Tokens (2)))];
         when others =>
            Out_Sides := [Top    => Opt_Margin.Val (To_MV (Tokens (1))),
                          Right  => Opt_Margin.Val (To_MV (Tokens (2))),
                          Bottom => Opt_Margin.Val (To_MV (Tokens (3))),
                          Left   => Opt_Margin.Val (To_MV (Tokens (4)))];
      end case;

      return True;
   end Parse_Margin_Shorthand;

   --  A <line-width> (CSS Backgrounds 3 4.3): a length, or thin, medium
   --  or thick.
   function Parse_Line_Width (Input : String; L : out Parsed_Length) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      K : constant Length_Value :=
        (if V = "thin" then Thin_Width
         elsif V = "medium" then Medium_Width
         elsif V = "thick" then Thick_Width
         else Zero_Length);
   begin
      if V in "thin" | "medium" | "thick" then
         L := (Amount => K.Amount, Unit => K.Unit);
         return True;
      end if;
      return Parse_Length (V, L);
   end Parse_Line_Width;

   function Parse_Border_Width (Input : String; Out_Width : out Border_Width_Value) return Boolean is
      Tokens : Token_Vectors.Vector;
      W      : array (1 .. 4) of Length_Value := [others => Zero_Length];
      Count  : Natural := 0;
      L      : Parsed_Length;
   begin
      Out_Width := Default_Border_Width;
      Split_Whitespace_Tokens (Input, Tokens);
      if Natural (Tokens.Length) not in 1 .. 4 then
         return False;
      end if;
      for T of Tokens loop
         if not Parse_Line_Width (To_String (T), L) then
            return False;
         end if;
         Count := Count + 1;
         W (Count) := To_Length (L);
      end loop;

      case Count is
         when 1 => Out_Width := Border_Width (W (1));
         when 2 => Out_Width := Border_Width (W (1), W (2));
         when 3 => Out_Width := Border_Width (W (1), W (2), W (3), W (2));
         when others => Out_Width := Border_Width (W (1), W (2), W (3), W (4));
      end case;

      return True;
   end Parse_Border_Width;

   function Parse_Border_Radius (Input : String; Out_Radius : out Border_Radius_Value) return Boolean is
      L : Length_Vectors.Vector;
   begin
      if not Parse_Length_List (Input, L) then
         return False;
      end if;

      case Natural (L.Length) is
         when 1 => Out_Radius := Radius (To_Length (L (1)));
         when 2 => Out_Radius := Radius (To_Length (L (1)), To_Length (L (2)));
         when 3 => Out_Radius := Radius (To_Length (L (1)), To_Length (L (2)), To_Length (L (3)), To_Length (L (2)));
         when others => Out_Radius := Radius (To_Length (L (1)), To_Length (L (2)), To_Length (L (3)), To_Length (L (4)));
      end case;

      return True;
   end Parse_Border_Radius;

   function Parse_Border_Style_Value
     (Input : String; Out_Style : out Border_Style_Kind) return Boolean
   is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "none" then
         Out_Style := None_Style;
      elsif V = "hidden" then
         Out_Style := Hidden;
      elsif V = "dotted" then
         Out_Style := Dotted;
      elsif V = "dashed" then
         Out_Style := Dashed;
      elsif V = "solid" then
         Out_Style := Solid;
      elsif V = "double" then
         Out_Style := Double;
      elsif V = "groove" then
         Out_Style := Groove;
      elsif V = "ridge" then
         Out_Style := Ridge;
      elsif V = "inset" then
         Out_Style := Inset;
      elsif V = "outset" then
         Out_Style := Outset;
      else
         return False;
      end if;

      return True;
   end Parse_Border_Style_Value;

   procedure Parse_Border_Shorthand_Components
     (Input      : String;
      Has_Width  : out Boolean;
      Out_Width  : out Parsed_Length;
      Has_Style  : out Boolean;
      Out_Style  : out Border_Style_Kind;
      Has_Color  : out Boolean;
      Out_Color  : out Color_Value;
      All_Read   : out Boolean)
   is
      Tokens : Token_Vectors.Vector;
      L      : Parsed_Length;
      S      : Border_Style_Kind;
      Col    : Color_Value;
   begin
      Has_Width := False;
      Has_Style := False;
      Has_Color := False;
      All_Read := True;
      Out_Width := (others => <>);
      Out_Style := None_Style;
      Out_Color := C (Current_Color);

      Split_Whitespace_Tokens (Input, Tokens);
      for T of Tokens loop
         declare
            Tok : constant String := To_String (T);
         begin
            if Parse_Line_Width (Tok, L) then
               Has_Width := True;
               Out_Width := L;
            elsif Parse_Border_Style_Value (Tok, S) then
               Has_Style := True;
               Out_Style := S;
            elsif Parse_Color (Tok, Col) then
               Has_Color := True;
               Out_Color := Col;
            else
               --  CSS drops a declaration over one token it cannot
               --  read, and tools/css_to_ada.py stops at the first.
               All_Read := False;
            end if;
         end;
      end loop;
   end Parse_Border_Shorthand_Components;

   --  A <font-weight> (CSS Fonts 4 2.2): normal, bold, bolder, lighter
   --  or a hundred from 100 to 900, and Adi's name for each hundred.
   function Parse_Font_Weight (Input : String; W : out Font_Weight_Value) return Boolean is
      V : constant String := Lower (Trimmed (Input));
   begin
      W := Weight_Normal;
      if V = "100" or else V = "thin" then W := Weight_Thin;
      elsif V = "200" or else V = "extra-light" or else V = "ultralight" then W := Weight_Extra_Light;
      elsif V = "300" or else V = "light" then W := Weight_Light;
      elsif V = "400" or else V = "normal" then W := Weight_Normal;
      elsif V = "500" or else V = "medium" then W := Weight_Medium;
      elsif V = "600" or else V = "semi-bold" or else V = "semibold" then W := Weight_Semi_Bold;
      elsif V = "700" or else V = "bold" then W := Weight_Bold;
      elsif V = "800" or else V = "extra-bold" or else V = "extrabold" then W := Weight_Extra_Bold;
      elsif V = "900" or else V = "black" then W := Weight_Black;
      elsif V = "bolder" then W := Weight_Bolder;
      elsif V = "lighter" then W := Weight_Lighter;
      else
         return False;
      end if;
      return True;
   end Parse_Font_Weight;

   --  A <font-size> (CSS Fonts 4 2.5): an <absolute-size> as browsers
   --  have them for a medium of 16px, larger or smaller as 1.2 times the
   --  parent's size or under it, or a length.
   function Parse_Font_Size (Input : String; L : out Length_Value) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      P : Parsed_Length;
   begin
      L := Default_Font_Size;
      if V = "xx-small" then L := Px (9.0);
      elsif V = "x-small" then L := Px (10.0);
      elsif V = "small" then L := Px (13.0);
      elsif V = "medium" then L := Px (16.0);
      elsif V = "large" then L := Px (18.0);
      elsif V = "x-large" then L := Px (24.0);
      elsif V = "xx-large" then L := Px (32.0);
      elsif V = "xxx-large" then L := Px (48.0);
      elsif V = "larger" then L := Em (6.0 / 5.0);
      elsif V = "smaller" then L := Em (5.0 / 6.0);
      elsif Parse_Length (V, P) then L := To_Length (P);
      else
         return False;
      end if;
      return True;
   end Parse_Font_Size;

   --  A <line-height>: normal, a number, or a length.
   function Parse_Line_Height (Input : String; LH : out Line_Height_Value) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      F : Float;
      P : Parsed_Length;
   begin
      LH := Normal_Line_Height;
      if V = "normal" then
         return True;
      elsif Number_Value (V, F, Least => 0.0) then
         LH := Line_Height (F);
         return True;
      elsif Parse_Length (V, P) then
         LH := Line_Height (To_Length (P));
         return True;
      end if;
      return False;
   end Parse_Line_Height;

   --  An <angle> an oblique font-style takes: -90deg to 90deg.
   function Is_Oblique_Angle (Input : String) return Boolean is
      F : Float;
   begin
      return Parse_Angle (Input, F) and then abs F <= 90.0;
   end Is_Oblique_Angle;

   --  The font system keywords (CSS Fonts 4 2.8), the fonts of the
   --  platform's own controls.
   function Is_System_Font (V : String) return Boolean is
     (V in "caption" | "icon" | "menu" | "message-box" | "small-caption" | "status-bar");

   --  The keywords of font-stretch's CSS 3 values, which the font
   --  shorthand takes and Adi does not lay out.
   function Is_Font_Width_Keyword (V : String) return Boolean is
     (V in "ultra-condensed" | "extra-condensed" | "condensed" | "semi-condensed"
         | "semi-expanded" | "expanded" | "extra-expanded" | "ultra-expanded");

   --  V with each run of white space one space, for the keyword pairs.
   function One_Spaced (V : String) return String is
      R    : Unbounded_String;
      Gap  : Boolean := False;
   begin
      for C of V loop
         if Is_Whitespace (C) then
            Gap := Length (R) > 0;
         else
            if Gap then
               Append (R, ' ');
               Gap := False;
            end if;
            Append (R, C);
         end if;
      end loop;
      return To_String (R);
   end One_Spaced;

   --  V, single-spaced, without an <overflow-position> (safe or unsafe)
   --  before a position, which the alignment values do not keep (CSS
   --  Box Alignment 3 4.4); first baseline as baseline where Baseline.
   --  "" where safe or unsafe stands before anything else.
   function Unqualified (V : String; Baseline : Boolean) return String is
      function Position (P : String) return String is
        (if P in "start" | "end" | "self-start" | "self-end"
               | "flex-start" | "flex-end" | "center" | "left" | "right"
         then P else "");
   begin
      if V'Length > 5 and then V (V'First .. V'First + 4) = "safe " then
         return Position (V (V'First + 5 .. V'Last));
      elsif V'Length > 7 and then V (V'First .. V'First + 6) = "unsafe " then
         return Position (V (V'First + 7 .. V'Last));
      elsif Baseline and then V = "first baseline" then
         return "baseline";
      end if;
      return V;
   end Unqualified;

   -------------------------------------------------
   --  Grid tracks (CSS Grid 7.2, 7.4, 7.6 to 7.8)
   -------------------------------------------------

   --  A <track-breadth>, T lower case and trimmed.
   function Parse_Track_Breadth (T : String; Size : out Track_Max) return Boolean is
      Num : Float;
      L   : Parsed_Length;
   begin
      Size := (Kind => By_Auto);
      if T = "min-content" then
         Size := (Kind => By_Min_Content);
      elsif T = "max-content" then
         Size := (Kind => By_Max_Content);
      elsif Ends_With (T, "fr") then
         if not Parse_Number (T (T'First .. T'Last - 2), Num) or else Num < 0.0 then
            return False;
         end if;
         Size := (By_Flex, Num);
      elsif T /= "auto" then
         if not Parse_Length (T, L) then
            return False;
         end if;
         --  Negative only where a calc() folded to a plain length.
         if L.Unit /= Calc then
            L.Amount := Float'Max (0.0, L.Amount);
         end if;
         Size := (By_Length, To_Length (L));
      end if;
      return True;
   end Parse_Track_Breadth;

   --  A <track-size>, T lower case and trimmed.
   function Parse_Track_Size (T : String; Track : out Grid_Track) return Boolean is
      function Is_Call (Name : String) return Boolean is
        (T'Length > Name'Length + 1
         and then T (T'First .. T'First + Name'Length - 1) = Name
         and then T (T'Last) = ')');
      Low, High : Track_Max;

      --  Size as a minimum; an fr on its own has an auto one.
      function As_Minimum (Size : Track_Max) return Track_Min is
        (case Size.Kind is
            when By_Length         => (By_Length, Size.Length),
            when By_Auto | By_Flex => (Kind => By_Auto),
            when By_Min_Content    => (Kind => By_Min_Content),
            when By_Max_Content    => (Kind => By_Max_Content));
   begin
      Track := Auto_Track;
      if Is_Call ("minmax(") then
         declare
            Inner : String renames T (T'First + 7 .. T'Last - 1);
            First : constant String := First_List_Item (Inner);
         begin
            if First'Length = Inner'Length
              or else not Parse_Track_Breadth (Trimmed (First), Low)
              or else not Parse_Track_Breadth
                (Trimmed (Inner (Inner'First + First'Length + 1 .. Inner'Last)), High)
              or else Low.Kind = By_Flex
            then
               return False;
            end if;
            Track := Minmax_Track (As_Minimum (Low), High);
         end;
      elsif Is_Call ("fit-content(") then
         if not Parse_Track_Breadth (Trimmed (T (T'First + 12 .. T'Last - 1)), High)
           or else High.Kind /= By_Length
         then
            return False;
         end if;
         Track := Fit_Content_Track (High.Length);
      elsif Parse_Track_Breadth (T, High) then
         Track := Minmax_Track (As_Minimum (High), High);
      else
         return False;
      end if;
      return True;
   end Parse_Track_Size;

   --  The last character of the track token starting at From: a function
   --  to its closing parenthesis, else up to a space, a bracket or a
   --  quote.
   function Track_Token_End (V : String; From : Positive) return Positive is
      Depth : Natural := 0;
   begin
      for K in From .. V'Last loop
         if V (K) = '(' then
            Depth := Depth + 1;
         elsif V (K) = ')' then
            if Depth <= 1 then
               return K;
            end if;
            Depth := Depth - 1;
         elsif Depth = 0 and then K > From
           and then (Is_CSS_Space (V (K)) or else V (K) in '[' | ']' | '"' | ''')
         then
            return K - 1;
         end if;
      end loop;
      return V'Last;
   end Track_Token_End;

   --  A track list and how many tracks it names. Count stands where the
   --  sizes are not held: a list of more than Max_Grid_Tracks, or rows
   --  written as a count.
   type Counted_Tracks is record
      Count : Natural := 0;
      List  : Grid_Track_List;
   end record;

   --  What a track list is written for: a template's columns or rows,
   --  `none`, a plain count (Adi's own) and repeat() among its values; a
   --  template beside area strings, without the three; or
   --  grid-auto-columns and grid-auto-rows, sizes alone.
   type Track_List_Use is (For_Columns, For_Rows, For_Areas, For_Auto_Tracks);

   --  Input as a track list (CSS Grid 7.2). Past Max_Grid_Tracks a list
   --  gives up its sizes, and columns their line names; one with an
   --  auto-repeat, whose count is not known, and one of auto tracks are
   --  refused there. Names past Adi.Grid_Lines' limits refuse the list.
   function Parse_Tracks
     (Input : String; Used : Track_List_Use; T : out Counted_Tracks) return Boolean
   is
      --  As written, for the names, and lowered, for the rest.
      Src     : constant String  := Trimmed (Input);
      V       : constant String  := Lower (Src);
      Names   : Adi.Grid_Lines.Name_Builder;
      --  An auto-repeat's own names, and the tracks before it.
      Pattern : Adi.Grid_Lines.Name_Builder;
      Before  : Natural := 0;
      N       : Integer;

      --  A count of tracks as written; CSS_Integer saturates past it.
      subtype Track_Count is Integer range 1 .. Integer'Last - 1;

      procedure Append (Track : Grid_Track) is
      begin
         if T.Count < Natural'Last then
            T.Count := T.Count + 1;
         end if;
         if T.Count <= Max_Grid_Tracks then
            T.List.Tracks (T.Count) := Track;
         end if;
      end Append;

      --  The names of one bracketed group, V (First .. Last) inside the
      --  brackets, as written, given to the line after the tracks so far.
      function Read_Names
        (First, Last : Positive; To : in out Adi.Grid_Lines.Name_Builder; Offset : Natural)
         return Boolean
      is
         K : Positive := First;
      begin
         if T.Count >= Adi.Grid_Lines.Max_Named_Line or else Used = For_Auto_Tracks then
            return False;
         end if;
         while K <= Last loop
            if Is_CSS_Space (V (K)) then
               K := K + 1;
            else
               declare
                  Start : constant Positive := K;
               begin
                  while K <= Last and then not Is_CSS_Space (V (K)) loop
                     K := K + 1;
                  end loop;
                  declare
                     Name : String renames
                       Src (Src'First + (Start - V'First) .. Src'First + (K - 1 - V'First));
                  begin
                     if not Adi.Grid_Lines.Is_Name (Name) then
                        return False;
                     end if;
                     Adi.Grid_Lines.Add (To, T.Count - Offset + 1, Name);
                  end;
               end;
            end if;
         end loop;
         return Adi.Grid_Lines.Valid (To);
      end Read_Names;

      type List_Place is (Outside, In_Repeat, In_Auto_Repeat);

      function Read_List
        (First, Last : Positive; Place : List_Place; Sizes : out Natural) return Boolean;

      --  repeat(N, list), V (First .. Last) the whole token: the list N
      --  times, or once for auto-fill and auto-fit. Once the sizes are
      --  past the cap and the list names no line, the rest of the
      --  repeats only count.
      function Read_Repeat (First, Last : Positive) return Boolean is
         Comma : constant Natural := Ada.Strings.Fixed.Index (V (First .. Last), ",");
         Times : Integer;
         Sizes : Natural;
      begin
         if Used in For_Areas | For_Auto_Tracks or else Comma = 0 or else Comma + 1 > Last - 1 then
            return False;
         end if;
         declare
            Count : constant String := Trimmed (V (First + 7 .. Comma - 1));
         begin
            if Count in "auto-fill" | "auto-fit" then
               Before := T.Count;
               if T.List.Repeat.Kind /= No_Auto_Repeat
                 or else not Read_List (Comma + 1, Last - 1, In_Auto_Repeat, Sizes)
                 or else Sizes = 0 or else T.Count > Max_Grid_Tracks
               then
                  return False;
               end if;
               T.List.Repeat :=
                 (if Count = "auto-fill"
                  then (Auto_Fill, Before + 1, T.Count,
                        Line_Names (Adi.Grid_Lines.Normal_Form (Pattern)))
                  else (Auto_Fit, Before + 1, T.Count,
                        Line_Names (Adi.Grid_Lines.Normal_Form (Pattern))));
               return True;
            elsif not CSS_Integer (Count, Times) or else Times not in Track_Count then
               return False;
            end if;
         end;
         for R in 1 .. Times loop
            declare
               Count_Before : constant Natural := T.Count;
               Named_Before : constant String := Adi.Grid_Lines.Normal_Form (Names);
            begin
               if not Read_List (Comma + 1, Last - 1, In_Repeat, Sizes) or else Sizes = 0 then
                  return False;
               end if;
               if T.Count > Max_Grid_Tracks and then R < Times
                 and then Adi.Grid_Lines.Normal_Form (Names) = Named_Before
               then
                  declare
                     Each : constant Natural := T.Count - Count_Before;
                     Rest : constant Natural := Times - R;
                  begin
                     exit when Each = 0;
                     T.Count := (if Rest > (Natural'Last - T.Count) / Each
                                 then Natural'Last
                                 else T.Count + Rest * Each);
                  end;
                  exit;
               end if;
            end;
         end loop;
         return True;
      end Read_Repeat;

      --  Tokens of V (First .. Last): bracketed names, sizes, and
      --  outside a repeat, repeat(); Sizes is the sizes read.
      function Read_List
        (First, Last : Positive; Place : List_Place; Sizes : out Natural) return Boolean
      is
         I     : Positive := First;
         Close : Natural;
         Track : Grid_Track;
         --  Whether a bracketed group was the last token: two never meet.
         Named : Boolean := False;
      begin
         Sizes := 0;
         while I <= Last loop
            if Is_CSS_Space (V (I)) then
               I := I + 1;
            elsif V (I) = '[' then
               Close := Ada.Strings.Fixed.Index (V (I .. Last), "]");
               if Close = 0 or else Named
                 or else not (if Place = In_Auto_Repeat
                              then Read_Names (I + 1, Close - 1, Pattern, Before)
                              else Read_Names (I + 1, Close - 1, Names, 0))
               then
                  return False;
               end if;
               Named := True;
               I := Close + 1;
            else
               Close := Track_Token_End (V (I .. Last), I);
               if Close - I > 6 and then V (I .. I + 6) = "repeat(" and then V (Close) = ')' then
                  if Place /= Outside or else not Read_Repeat (I, Close) then
                     return False;
                  end if;
               elsif Parse_Track_Size (V (I .. Close), Track) then
                  Append (Track);
               else
                  return False;
               end if;
               Sizes := Sizes + 1;
               Named := False;
               I := Close + 1;
            end if;
         end loop;
         return True;
      end Read_List;

      Sizes : Natural;
   begin
      T := (others => <>);
      if V'Length = 0 then
         return False;
      elsif Used in For_Columns | For_Rows and then V = "none" then
         return True;
      elsif Used in For_Columns | For_Rows and then CSS_Integer (V, N) and then N /= 0 then
         --  As many equal columns; rows sized by their content. 0 is a length.
         if N not in Track_Count then
            return False;
         end if;
         T.Count := N;
         if Used = For_Columns and then N <= Max_Grid_Tracks then
            for K in 1 .. N loop
               T.List.Tracks (K) := Fr_Track (1.0);
            end loop;
            T.List.Count := N;
         end if;
         return True;
      elsif not Read_List (V'First, V'Last, Outside, Sizes) or else T.Count = 0 then
         return False;
      end if;

      if T.Count <= Max_Grid_Tracks then
         T.List.Count := T.Count;
      elsif Used = For_Auto_Tracks or else T.List.Repeat.Kind /= No_Auto_Repeat then
         return False;
      else
         T.List := Default_Grid_Track_List;
      end if;
      if T.List.Count > 0 or else Used /= For_Columns then
         T.List.Names := Line_Names (Adi.Grid_Lines.Normal_Form (Names));
      end if;
      if Used = For_Auto_Tracks and then T.Count = 1 and then T.List.Tracks (1) = Auto_Track then
         T := (others => <>);
      end if;
      return Is_Valid (T.List);
   end Parse_Tracks;

   --  What the grid shorthand sets, each at its initial value.
   type Grid_Parts is record
      Columns, Rows           : Counted_Tracks;
      Auto_Columns, Auto_Rows : Counted_Tracks;
      Areas                   : Grid_Areas_Value     := No_Grid_Areas;
      Flow                    : Grid_Auto_Flow_Value := Default_Grid_Auto_Flow;
   end record;

   --  The first '/' of V outside quotes and parentheses, 0 for none.
   function Slash_In (V : String) return Natural is
      Depth : Natural := 0;
      Quote : Character := ASCII.NUL;
   begin
      for K in V'Range loop
         if Quote /= ASCII.NUL then
            if V (K) = Quote then
               Quote := ASCII.NUL;
            end if;
         else
            case V (K) is
               when '"' | ''' => Quote := V (K);
               when '('       => Depth := Depth + 1;
               when ')'       => Depth := Natural'Max (Depth, 1) - 1;
               when '/'       => if Depth = 0 then return K; end if;
               when others    => null;
            end case;
         end if;
      end loop;
      return 0;
   end Slash_In;

   --  [ names? string size? names? ]+, the rows of a grid-template with
   --  its areas: a row without a size is auto.
   function Parse_Area_Rows (V : String; G : in out Grid_Parts) return Boolean is
      Strings, Sizes : Unbounded_String;
      --  Whether the last string still waits for its size.
      Unsized : Boolean := False;
      --  Groups of names since the last string: one ends its row and one
      --  starts the next. Only the latter may stand before the first.
      Groups  : Natural range 0 .. 2 := 1;
      I       : Positive := V'First;
      Close   : Natural;

      procedure Settle is
      begin
         if Unsized then
            Append (Sizes, " auto");
         end if;
         Unsized := False;
      end Settle;
   begin
      while I <= V'Last loop
         if Is_CSS_Space (V (I)) then
            I := I + 1;
         else
            if V (I) in '"' | ''' then
               Close := Ada.Strings.Fixed.Index (V (I + 1 .. V'Last), [V (I)]);
               Settle;
               Unsized := True;
               Groups := 0;
            elsif V (I) = '[' then
               if Groups = 2 then
                  return False;
               end if;
               Groups := Groups + 1;
               Close := Ada.Strings.Fixed.Index (V (I .. V'Last), "]");
               Settle;
            elsif Unsized then
               Close := Track_Token_End (V, I);
               Unsized := False;
            else
               return False;
            end if;
            if Close = 0 then
               return False;
            end if;
            if V (I) in '"' | ''' then
               Append (Strings, V (I .. Close));
               Append (Strings, ' ');
            elsif V (I) = '[' and then Length (Sizes) > 0
              and then Element (Sizes, Length (Sizes)) = ']'
            then
               --  Both groups name the one line between the rows.
               Replace_Element (Sizes, Length (Sizes), ' ');
               Append (Sizes, V (I + 1 .. Close));
            else
               Append (Sizes, ' ');
               Append (Sizes, V (I .. Close));
            end if;
            I := Close + 1;
         end if;
      end loop;
      if Groups = 2 then
         return False;
      end if;
      Settle;
      declare
         Normal : constant String := Adi.Grid_Areas.Normal_Form (To_String (Strings));
         Areas  : constant Opt_Grid_Areas.Optional :=
           (if Normal = "" then Opt_Grid_Areas.Unset else Set_Grid_Areas (Normal));
      begin
         if not Opt_Grid_Areas.Is_Set (Areas) then
            return False;
         end if;
         G.Areas := Areas.Value;
      end;
      return Parse_Tracks (To_String (Sizes), For_Areas, G.Rows);
   end Parse_Area_Rows;

   --  grid-template (CSS Grid 7.4): none, rows / columns, or area strings
   --  with their rows' sizes and names, and the columns.
   function Parse_Grid_Template (V : String; G : out Grid_Parts) return Boolean is
      Slash : constant Natural := Slash_In (V);
      Rows  : String renames V (V'First .. (if Slash = 0 then V'Last else Slash - 1));
   begin
      G := (others => <>);
      if Slash = 0 and then Lower (Trimmed (V)) = "none" then
         return True;
      elsif (for some C of Rows => C in '"' | ''') then
         return Parse_Area_Rows (Rows, G)
           and then (Slash = 0
                     or else Parse_Tracks (V (Slash + 1 .. V'Last), For_Areas, G.Columns));
      end if;
      return Slash > 0
        and then Parse_Tracks (Rows, For_Rows, G.Rows)
        and then Parse_Tracks (V (Slash + 1 .. V'Last), For_Columns, G.Columns);
   end Parse_Grid_Template;

   --  grid (CSS Grid 7.8): a grid-template, or auto-flow with dense or
   --  not on one side of the slash, that side's auto tracks after it, and
   --  the other side's template.
   function Parse_Grid (V : String; G : out Grid_Parts) return Boolean is
      Slash : constant Natural := Slash_In (V);

      --  "[ auto-flow && dense? ] auto-tracks?"
      function Read_Flow
        (Text : String; Dense : out Boolean; Tracks : out Counted_Tracks) return Boolean
      is
         W    : constant String := One_Spaced (Lower (Text)) & " ";
         Skip : constant Natural :=
           (if Fix.Index (W, "auto-flow dense ") = W'First
              or else Fix.Index (W, "dense auto-flow ") = W'First then 16
            elsif Fix.Index (W, "auto-flow ") = W'First then 10
            else 0);
         Rest : String renames W (W'First + Skip .. W'Last);
      begin
         Dense := Skip = 16;
         Tracks := (others => <>);
         return Skip > 0
           and then (Rest'Length = 0 or else Parse_Tracks (Rest, For_Auto_Tracks, Tracks));
      end Read_Flow;

      Dense : Boolean;
   begin
      if Parse_Grid_Template (V, G) then
         return True;
      end if;
      G := (others => <>);
      if Slash = 0 then
         return False;
      elsif Read_Flow (V (V'First .. Slash - 1), Dense, G.Auto_Rows) then
         G.Flow := (if Dense then Flow_Row_Dense else Flow_Row);
         return Parse_Tracks (V (Slash + 1 .. V'Last), For_Columns, G.Columns);
      elsif Read_Flow (V (Slash + 1 .. V'Last), Dense, G.Auto_Columns) then
         G.Flow := (if Dense then Flow_Column_Dense else Flow_Column);
         return Parse_Tracks (V (V'First .. Slash - 1), For_Rows, G.Rows);
      end if;
      return False;
   end Parse_Grid;

   --  grid-auto-flow, V lower case and single-spaced.
   function Parse_Auto_Flow (V : String; F : out Grid_Auto_Flow_Value) return Boolean is
   begin
      F := (if V = "column" then Flow_Column
            elsif V in "dense" | "row dense" | "dense row" then Flow_Row_Dense
            elsif V in "column dense" | "dense column" then Flow_Column_Dense
            else Flow_Row);
      return F /= Flow_Row or else V = "row";
   end Parse_Auto_Flow;

   --  The box alignment values of the flex and grid properties, V lower case
   --  and single-spaced: start and end read as flex-start and flex-end, and
   --  so do an item's self-start and self-end.
   function Parse_Justify_Content (Text : String; J : out Justify_Content_Value) return Boolean is
      V : constant String := Unqualified (Text, False);
   begin
      J := Default_Justify_Content;
      if V = "normal" then J := Normal;
      elsif V = "stretch" then J := Stretch;
      elsif V in "flex-start" | "start" then J := Flex_Start;
      elsif V in "flex-end" | "end" then J := Flex_End;
      elsif V = "center" then J := Center;
      elsif V = "left" then J := Justify_Left;
      elsif V = "right" then J := Justify_Right;
      elsif V = "space-between" then J := Space_Between;
      elsif V = "space-around" then J := Space_Around;
      elsif V = "space-evenly" then J := Space_Evenly;
      else
         return False;
      end if;
      return True;
   end Parse_Justify_Content;

   function Parse_Flex_Direction (V : String; D : out Flex_Direction_Value) return Boolean is
   begin
      D := Default_Flex_Direction;
      if V = "row" then D := Row;
      elsif V = "row-reverse" then D := Row_Reverse;
      elsif V = "column" then D := Column;
      elsif V = "column-reverse" then D := Column_Reverse;
      else
         return False;
      end if;
      return True;
   end Parse_Flex_Direction;

   function Parse_Flex_Wrap (V : String; W : out Flex_Wrap_Value) return Boolean is
   begin
      W := Default_Flex_Wrap;
      if V = "nowrap" then W := No_Wrap;
      elsif V = "wrap" then W := Wrap;
      elsif V = "wrap-reverse" then W := Wrap_Reverse;
      else
         return False;
      end if;
      return True;
   end Parse_Flex_Wrap;

   function Parse_Align_Items (Text : String; A : out Align_Items_Value) return Boolean is
      V : constant String := Unqualified (Text, True);
   begin
      A := Default_Align_Items;
      if V = "normal" then A := Normal;
      elsif V in "flex-start" | "start" then A := Flex_Start;
      elsif V in "flex-end" | "end" then A := Flex_End;
      elsif V = "self-start" then A := Self_Start;
      elsif V = "self-end" then A := Self_End;
      elsif V = "center" then A := Center;
      elsif V = "baseline" then A := Baseline;
      elsif V = "stretch" then A := Stretch;
      else
         return False;
      end if;
      return True;
   end Parse_Align_Items;

   function Parse_Align_Self (Text : String; A : out Align_Self_Value) return Boolean is
      V : constant String := Unqualified (Text, True);
   begin
      A := Auto;
      if V = "auto" then A := Auto;
      elsif V = "normal" then A := Normal;
      elsif V in "flex-start" | "start" then A := Flex_Start;
      elsif V in "flex-end" | "end" then A := Flex_End;
      elsif V = "self-start" then A := Self_Start;
      elsif V = "self-end" then A := Self_End;
      elsif V = "center" then A := Center;
      elsif V = "baseline" then A := Baseline;
      elsif V = "stretch" then A := Stretch;
      else
         return False;
      end if;
      return True;
   end Parse_Align_Self;

   function Parse_Align_Content (Text : String; A : out Align_Content_Value) return Boolean is
      V : constant String := Unqualified (Text, False);
   begin
      A := Default_Align_Content;
      if V = "normal" then A := Normal;
      elsif V in "flex-start" | "start" then A := Flex_Start;
      elsif V in "flex-end" | "end" then A := Flex_End;
      elsif V = "center" then A := Center;
      elsif V = "space-between" then A := Space_Between;
      elsif V = "space-around" then A := Space_Around;
      elsif V = "space-evenly" then A := Space_Evenly;
      elsif V = "stretch" then A := Stretch;
      else
         return False;
      end if;
      return True;
   end Parse_Align_Content;

   --  justify-items (Items) or justify-self (CSS Box Alignment 3 6.2,
   --  6.3), V lower case with single spaces between its words.
   function Parse_Justify (V : String; Items : Boolean; J : out Justify_Value) return Boolean is
      --  A position after safe or unsafe.
      function Position (P : String) return Boolean is
      begin
         if P in "start" | "flex-start" then J := Justify_Start;
         elsif P in "end" | "flex-end" then J := Justify_End;
         elsif P = "self-start" then J := Justify_Self_Start;
         elsif P = "self-end" then J := Justify_Self_End;
         elsif P = "center" then J := Justify_Center;
         elsif P = "left" then J := Justify_Left;
         elsif P = "right" then J := Justify_Right;
         else
            return False;
         end if;
         return True;
      end Position;
   begin
      J := (if Items then Default_Justify_Items else Default_Justify_Self);
      if V = "auto" and then not Items then J := Justify_Auto;
      elsif V = "normal" then J := Justify_Normal;
      elsif V = "stretch" then J := Justify_Stretch;
      elsif V in "baseline" | "first baseline" then J := Justify_Baseline;
      elsif V = "last baseline" then J := Justify_Last_Baseline;
      elsif Items and then V = "legacy" then J := Justify_Legacy;
      elsif Items and then V in "legacy left" | "left legacy" then J := Justify_Legacy_Left;
      elsif Items and then V in "legacy right" | "right legacy" then J := Justify_Legacy_Right;
      elsif Items and then V in "legacy center" | "center legacy" then J := Justify_Legacy_Center;
      elsif V'Length > 5 and then V (V'First .. V'First + 4) = "safe " then
         return Position (V (V'First + 5 .. V'Last));
      elsif V'Length > 7 and then V (V'First .. V'First + 6) = "unsafe " then
         return Position (V (V'First + 7 .. V'Last));
      else
         return Position (V);
      end if;
      return True;
   end Parse_Justify;

   --  Which of the sizing properties a value is read for (CSS Sizing 3
   --  3.1-3.3): auto is a preferred or minimum size, none a maximum one,
   --  where Size_Value holds it as Auto_Size, no limit.
   type Size_Property is (Preferred_Size, Minimum_Size, Maximum_Size);

   function Parse_Size_Value
     (Input    : String;
      Out_Size : out Size_Value;
      Of_Size  : Size_Property := Preferred_Size) return Boolean
   is
      V : constant String := Lower (Trimmed (Input));
      L : Parsed_Length;
   begin
      Out_Size := Auto_Size;
      if V = (if Of_Size = Maximum_Size then "none" else "auto") then
         Out_Size := Auto_Size;
      elsif V = "min-content" then
         Out_Size := Min_Content_Size;
      elsif V = "max-content" then
         Out_Size := Max_Content_Size;
      elsif V = "fit-content" then
         Out_Size := Fit_Content_Size;
      elsif Parse_Length (V, L) then
         Out_Size := Size (To_Length (L));
      else
         return False;
      end if;
      return True;
   end Parse_Size_Value;

   function Parse_Box_Shadow (Input : String; Out_Shadow : out Box_Shadow_Value) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      Col : Color_Value;
      Len_Text : Unbounded_String;
      Lens : Length_Vectors.Vector;
      Len_Count   : Natural := 0;
      Signed_Blur : Boolean := False;
   begin
      if V = "none" then
         Out_Shadow := No_Shadow;
         return True;
      end if;

      --  The colour is one token, before or after the lengths; the
      --  others are the length list. tools/css_to_ada.py takes the
      --  first token that is a colour too.
      Col := RGBA (0, 0, 0, 0.25);
      declare
         Tokens : Token_Vectors.Vector;
         Found  : Color_Value;
         Where  : Natural := 0;
      begin
         Split_Whitespace_Tokens (V, Tokens);
         for J in Tokens.First_Index .. Tokens.Last_Index loop
            if Parse_Color (To_String (Tokens (J)), Found) then
               Col := Found;
               Where := J;
               exit;
            end if;
         end loop;
         for J in Tokens.First_Index .. Tokens.Last_Index loop
            if J /= Where then
               if Length (Len_Text) > 0 then
                  Append (Len_Text, " ");
               end if;
               Append (Len_Text, To_String (Tokens (J)));
               Len_Count := Len_Count + 1;
               if Len_Count = 3 then
                  Signed_Blur := Element (Tokens (J), 1) = '-';
               end if;
            end if;
         end loop;
      end;

      --  A negative blur is invalid (CSS Backgrounds 3 7.1), one from a
      --  calc() aside.
      if not Parse_Length_List (Trimmed (To_String (Len_Text)), Lens)
        or else Natural (Lens.Length) < 2
        or else (Signed_Blur and then Lens (3).Amount < 0.0)
      then
         return False;
      end if;

      Out_Shadow := Shadow (
         Offset_X => To_Length (Lens (1)),
         Offset_Y => To_Length (Lens (2)),
         Blur     => (if Lens.Length > 2 then To_Length (Lens (3)) else Px (0.0)),
         Spread   => (if Lens.Length > 3 then To_Length (Lens (4)) else Px (0.0)),
         Color    => Col);

      return True;
   end Parse_Box_Shadow;

   function Parse_Transition_Duration (Input : String; Seconds : out Float) return Boolean is
      V : constant String := Lower (Trimmed (Input));
      N : Float;
   begin
      if V = "0" then
         Seconds := 0.0;
         return True;
      elsif Ends_With (V, "ms") and then V'Length > 2 then
         if Parse_Number (V (V'First .. V'Last - 2), N) then
            Seconds := N / 1000.0;
            return True;
         end if;
      elsif Ends_With (V, "s") and then V'Length > 1 then
         if Parse_Number (V (V'First .. V'Last - 1), N) then
            Seconds := N;
            return True;
         end if;
      end if;

      return False;
   end Parse_Transition_Duration;

   function Parse_Transition_Easing (Input : String; Easing : out Easing_Kind) return Boolean is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "linear" then
         Easing := Linear;
      elsif V = "ease-in" then
         Easing := Ease_In;
      elsif V = "ease-out" then
         Easing := Ease_Out;
      elsif V = "ease-in-out" or else V = "ease" then
         Easing := Ease_In_Out;
      else
         return False;
      end if;

      return True;
   end Parse_Transition_Easing;

   function Parse_Transition_Property (Input : String; Properties : out Property_Set) return Boolean is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "all" then
         Properties := All_Properties;
      elsif V = "color" then
         Properties := Props (Prop_Color);
      elsif V = "background-color" or else V = "background" then
         Properties := Props (Prop_Background_Color);
      elsif V = "border-color" then
         Properties := Props (Prop_Border_Color);
      elsif V = "border-width" then
         Properties := Props (Prop_Border_Width);
      elsif V = "border-radius" then
         Properties := Props (Prop_Border_Radius);
      elsif V = "padding" then
         Properties := Props (Prop_Padding);
      elsif V = "margin" then
         Properties := Props (Prop_Margin);
      elsif V = "opacity" then
         Properties := Props (Prop_Opacity);
      elsif V = "box-shadow" then
         Properties := Props (Prop_Box_Shadow);
      elsif V = "font-size" then
         Properties := Props (Prop_Font_Size);
      elsif V = "none" then
         Properties := No_Properties;
      else
         return False;
      end if;

      return True;
   end Parse_Transition_Property;

   --  A comma-separated transition list gives every entry its own timing,
   --  which Transition_Spec cannot hold: it carries one duration and one
   --  easing for the whole set. The first entry supplies those and the
   --  properties are unioned, so listing several still animates all of them.
   function Parse_Transition (Input : String; Out_Transition : out Transition_Spec) return Boolean is
      V : constant String := Lower (Trimmed (Input));

      Duration : Float := 0.0;
      Duration_Set : Boolean := False;
      Easing : Easing_Kind := Ease_In_Out;
      Properties : Property_Set := No_Properties;

      Is_First : Boolean := True;

      --  Read one entry, folding its property into the running union and,
      --  for the first entry only, taking the timing.
      procedure Take_Entry (Text : String) is
         Pos        : Positive := Text'First;
         Named      : Boolean := False;
         Entry_Props : Property_Set := All_Properties;
         Tmp_Duration : Float;
         Tmp_Easing   : Easing_Kind;
         Tmp_Props    : Property_Set;
      begin
         while Pos <= Text'Last loop
            while Pos <= Text'Last and then Is_Whitespace (Text (Pos)) loop
               Pos := Pos + 1;
            end loop;
            exit when Pos > Text'Last;

            declare
               Token_End : Natural := Pos;
            begin
               while Token_End <= Text'Last
                 and then not Is_Whitespace (Text (Token_End))
               loop
                  Token_End := Token_End + 1;
               end loop;

               declare
                  Token : constant String := Text (Pos .. Token_End - 1);
               begin
                  if Parse_Transition_Duration (Token, Tmp_Duration) then
                     if Is_First then
                        Duration := Tmp_Duration;
                        Duration_Set := True;
                     end if;
                  elsif Parse_Transition_Easing (Token, Tmp_Easing) then
                     if Is_First then
                        Easing := Tmp_Easing;
                     end if;
                  elsif Parse_Transition_Property (Token, Tmp_Props) then
                     Entry_Props := Tmp_Props;
                     Named := True;
                  end if;
               end;

               Pos := Token_End + 1;
            end;
         end loop;

         --  An entry naming no property means every property, as in CSS.
         if Named or else Text'Length > 0 then
            Properties := Properties + Entry_Props;
         end if;
         Is_First := False;
      end Take_Entry;

   begin
      if V = "none" then
         Out_Transition := No_Transition;
         return True;
      end if;

      if V'Length = 0 then
         return False;
      end if;

      --  Split at paren depth 0, or a timing function's own commas would
      --  each look like another entry. The splitter drops empty entries, so
      --  count the separators too: a leading, trailing or doubled comma
      --  would otherwise pass unnoticed.
      declare
         Entries : Token_Vectors.Vector;
         Depth   : Natural := 0;
         Commas  : Natural := 0;
      begin
         for C of V loop
            if C = '(' then
               Depth := Depth + 1;
            elsif C = ')' then
               Depth := Natural'Max (0, Depth - 1);
            elsif C = ',' and then Depth = 0 then
               Commas := Commas + 1;
            end if;
         end loop;

         Split_Comma_Tokens (V, Entries);
         if Natural (Entries.Length) /= Commas + 1 then
            return False;
         end if;

         for E of Entries loop
            Take_Entry (Trimmed (To_String (E)));
         end loop;
      end;

      --  Only the first entry's duration counts, so a list whose first
      --  entry has no duration is as invalid as a bare one.
      if not Duration_Set then
         return False;
      end if;

      Out_Transition := (Duration => Duration, Easing => Easing, Properties => Properties);
      return True;
   end Parse_Transition;

   function Parse_Part (Input : String; P : out Part_Kind) return Boolean is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "main" then P := Main_Part;
      elsif V = "label" then P := Label_Part;
      elsif V = "text" then P := Text_Part;
      elsif V = "cursor" then P := Cursor_Part;
      elsif V = "selected" then P := Selected_Part;
      elsif V = "icon" then P := Icon_Part;
      elsif V = "indicator" then P := Indicator_Part;
      elsif V = "scroll" then P := Scroll_Part;
      elsif V = "knob" then P := Knob_Part;
      elsif V = "scroll-x" then P := Scroll_X_Part;
      elsif V = "knob-x" then P := Knob_X_Part;
      elsif V = "items" then P := Items_Part;
      elsif V = "any" then P := Any_Part;
      elsif V = "custom" then P := Custom_Part;
      else
         return False;
      end if;

      return True;
   end Parse_Part;

   procedure Apply_Pseudo (Pseudo_Name : String;
                           Negated     : Boolean;
                           Part_Scope  : Boolean;
                           Selector    : in out State_Selector;
                           Has_State   : in out Boolean) is
      N : constant String := Lower (Trimmed (Pseudo_Name));
      S : Widget_State;
      Use_Part : Boolean := False;
   begin
      if N = "hover" or else N = "hovered" then
         S := State_Hovered;
         Use_Part := Part_Scope;
      elsif N = "active" or else N = "pressed" then
         S := State_Pressed;
         Use_Part := Part_Scope;
      elsif N = "focus" or else N = "focused" then
         S := State_Focused;
      elsif N = "disabled" then
         S := State_Disabled;
      elsif N = "enabled" then
         S := State_Disabled;
         if Part_Scope then
            if Negated then
               Selector.Part_Required (S) := True;
            else
               Selector.Part_Excluded (S) := True;
            end if;
         else
            if Negated then
               Selector.Widget_Required (S) := True;
            else
               Selector.Widget_Excluded (S) := True;
            end if;
         end if;
         Has_State := True;
         return;
      elsif N = "checked" or else N = "selected" then
         S := State_Selected;
      else
         return;
      end if;

      if Use_Part then
         if Negated then
            Selector.Part_Excluded (S) := True;
         else
            Selector.Part_Required (S) := True;
         end if;
      else
         if Negated then
            Selector.Widget_Excluded (S) := True;
         else
            Selector.Widget_Required (S) := True;
         end if;
      end if;

      Has_State := True;
   end Apply_Pseudo;

   procedure Parse_Pseudo_List (Input      : String;
                                Part_Scope : Boolean;
                                Selector   : in out State_Selector;
                                Has_State  : in out Boolean) is
      I : Positive := Input'First;
   begin
      while I <= Input'Last loop
         if Input (I) /= ':' then
            I := I + 1;
         elsif I + 4 <= Input'Last and then Lower (Input (I .. I + 4)) = ":not(" then
            declare
               J : Natural := I + 5;
            begin
               while J <= Input'Last and then Input (J) /= ')' loop
                  J := J + 1;
               end loop;

               if J <= Input'Last and then J > I + 5 then
                  declare
                     Inner : constant String := Trimmed (Input (I + 5 .. J - 1));
                     Name  : constant String := (if Inner'Length > 0 and then Inner (Inner'First) = ':'
                                                 then Inner (Inner'First + 1 .. Inner'Last)
                                                 else Inner);
                  begin
                     Apply_Pseudo (Name, True, Part_Scope, Selector, Has_State);
                  end;
               end if;

               I := (if J < Input'Last then J + 1 else Input'Last + 1);
            end;
         else
            declare
               J : Natural := I + 1;
            begin
               while J <= Input'Last and then
                 (Input (J) in 'a' .. 'z'
                  or else Input (J) in 'A' .. 'Z'
                  or else Input (J) in '0' .. '9'
                  or else Input (J) = '-')
               loop
                  J := J + 1;
               end loop;

               if J > I + 1 then
                  Apply_Pseudo (Input (I + 1 .. J - 1), False, Part_Scope, Selector, Has_State);
               end if;

               I := J;
            end;
         end if;
      end loop;
   end Parse_Pseudo_List;

   --  [severity] and [severity="critical"], taken off the selector text
   --  ahead of the colon split, the way :not() is handled above. A name
   --  the application never declared is reported rather than resolved to
   --  a selector that matches nothing: tools/css_to_ada.py answers the
   --  same question as a compile error, and the two pipelines agree.
   function Take_Property_Conditions
     (Input      : String;
      Remainder  : out Unbounded_String;
      Conditions : out Adi.Widget_Properties.Property_Conditions;
      Out_Error  : out Unbounded_String) return Boolean
   is
      use Adi.Widget_Properties;
      I : Positive := Input'First;

      function Unquoted (Text : String) return String is
         V : constant String := Trimmed (Text);
      begin
         if V'Length >= 2
           and then (V (V'First) = '"' or else V (V'First) = ''')
           and then V (V'Last) = V (V'First)
         then
            return V (V'First + 1 .. V'Last - 1);
         end if;
         return V;
      end Unquoted;

      --  Both halves become an Ada identifier in the generated sheet, so
      --  both are held to what one can be spelled from. The generator
      --  holds the same shape, or a selector one pipeline accepted would
      --  be refused by the other.
      function Is_Name (Text : String) return Boolean is
        (Text'Length > 0
         and then Text (Text'First) in 'a' .. 'z' | 'A' .. 'Z'
         and then (for all C of Text =>
                     C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_'));

      function Is_Value (Text : String) return Boolean is
        (Text'Length > 0
         and then Text (Text'First) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9'
         and then (for all C of Text =>
                     C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_'));

      function Take_One (Body_Text : String; Negated : Boolean)
        return Boolean
      is
         Eq : constant Natural := Fix.Index (Body_Text, "=");
      begin
         if Eq = 0 then
            declare
               Name : constant String := Trimmed (Body_Text);
               P    : Property;
            begin
               if not Is_Name (Name) then
                  Out_Error := To_Unbounded_String
                    ("'" & Name & "' is no widget property name");
                  return False;
               end if;

               P := Find_Property (Name);
               if P = No_Property then
                  Out_Error := To_Unbounded_String
                    ("Unknown widget property '" & Name & "'");
                  return False;
               end if;
               Conditions := Both
                 (Conditions,
                  (if Negated then Conditions_Excluding (P)
                   else Conditions_On (P)));
               return True;
            end;
         end if;

         --  ~=, |=, ^=, $=, *= match parts of a value, and < and >
         --  order it. The grammar here is equality and existence.
         if Eq > Body_Text'First
           and then Body_Text (Eq - 1) in '~' | '|' | '^' | '$' | '*'
                                        | '<' | '>' | '!'
         then
            Out_Error := To_Unbounded_String
              ("Unsupported attribute operator in '[" & Body_Text & "]'");
            return False;
         end if;

         declare
            Name : constant String := Trimmed (Body_Text (Body_Text'First .. Eq - 1));
            Text : constant String := Unquoted (Body_Text (Eq + 1 .. Body_Text'Last));
            P    : Property;
            V    : Property_Value;
         begin
            if not Is_Name (Name) then
               Out_Error := To_Unbounded_String
                 ("'" & Name & "' is no widget property name");
               return False;
            end if;

            if not Is_Value (Text) then
               Out_Error := To_Unbounded_String
                 ("'" & Text & "' is no widget property value");
               return False;
            end if;

            P := Find_Property (Name);
            if P = No_Property then
               Out_Error := To_Unbounded_String
                 ("Unknown widget property '" & Name & "'");
               return False;
            end if;

            V := Find_Value (P, Text);
            if V = No_Value then
               Out_Error := To_Unbounded_String
                 ("Unknown value '" & Text & "' for widget property '"
                  & Name & "'");
               return False;
            end if;

            Conditions := Both
              (Conditions,
               (if Negated then Conditions_Excluding (V)
                else Conditions_On (V)));
            return True;
         end;
      end Take_One;

      --  The end of a bracket group starting at Open, or 0 when it has
      --  none. A quoted ']' is part of the value rather than the close.
      function Bracket_End (Open : Positive) return Natural is
         J     : Natural := Open + 1;
         Quote : Character := ' ';
      begin
         while J <= Input'Last loop
            if Quote /= ' ' then
               if Input (J) = Quote then
                  Quote := ' ';
               end if;
            elsif Input (J) = '"' or else Input (J) = ''' then
               Quote := Input (J);
            elsif Input (J) = ']' then
               return J;
            end if;
            J := J + 1;
         end loop;
         return 0;
      end Bracket_End;

      --  Whether a :not( opens at I over a bracket group, which is the
      --  only shape a property condition takes inside it. Any other
      --  :not() is left for Parse_Pseudo_List.
      function Negation_At (I : Positive) return Boolean is
         J : Natural := I + 5;
      begin
         if I + 4 > Input'Last
           or else Lower (Input (I .. I + 4)) /= ":not("
         then
            return False;
         end if;

         while J <= Input'Last and then Input (J) = ' ' loop
            J := J + 1;
         end loop;
         return J <= Input'Last and then Input (J) = '[';
      end Negation_At;

   begin
      Remainder := Null_Unbounded_String;
      Conditions := No_Conditions;
      Out_Error := Null_Unbounded_String;

      while I <= Input'Last loop
         if Input (I) = '[' or else Negation_At (I) then
            declare
               Negated : constant Boolean := Input (I) /= '[';
               Open    : constant Positive :=
                 (if Negated
                  then Fix.Index (Input (I .. Input'Last), "[")
                  else I);
               Close   : constant Natural := Bracket_End (Open);
               Stop    : Natural := Close;
            begin
               if Close = 0 then
                  Out_Error := To_Unbounded_String
                    ("Unclosed attribute selector in '" & Input & "'");
                  return False;
               end if;

               if Negated then
                  Stop := Fix.Index (Input (Close .. Input'Last), ")");
                  if Stop = 0 then
                     Out_Error := To_Unbounded_String
                       ("Unclosed :not() in '" & Input & "'");
                     return False;
                  end if;
               end if;

               if Close = Open + 1
                 or else not Take_One (Input (Open + 1 .. Close - 1), Negated)
               then
                  if Length (Out_Error) = 0 then
                     Out_Error := To_Unbounded_String
                       ("Empty attribute selector in '" & Input & "'");
                  end if;
                  return False;
               end if;

               I := Stop + 1;
            end;
         else
            Append (Remainder, Input (I));
            I := I + 1;
         end if;
      end loop;

      return True;
   end Take_Property_Conditions;

   function Parse_Selector (Input     : String;
                            Out_Sel   : out Parsed_Selector;
                            Out_Error : out Unbounded_String;
                            Quiet     : Boolean := False) return Boolean is
      Conditions : Adi.Widget_Properties.Property_Conditions;
      Stripped   : Unbounded_String;
      Raw : Unbounded_String := To_Unbounded_String (Trimmed (Input));
      Base : Unbounded_String := Null_Unbounded_String;
      Part : Unbounded_String := Null_Unbounded_String;
      Widget_Pseudo : Unbounded_String := Null_Unbounded_String;
      Part_Pseudo : Unbounded_String := Null_Unbounded_String;
      Sep : Natural;
      Colon : Natural;
      Part_Scope : Boolean := False;
      use type Adi.Widget_Properties.Property_Conditions;

      --  A selector passed over costs its whole block, so it is
      --  reported the way an unsupported property is. Out_Error stays
      --  empty: it is for a selector that refuses the sheet, which is
      --  what a property condition the application never declared does.
      function Skip (Reason : String) return Boolean is
      begin
         if not Quiet then
            Unsupported_Selectors := Unsupported_Selectors + 1;
            Report
              ("css: selector '" & Shown (Trimmed (Input)) & "' " & Reason
               & "; the rule is dropped");
         end if;
         return False;
      end Skip;
   begin
      Out_Sel := (others => <>);
      Out_Error := Null_Unbounded_String;

      if not Take_Property_Conditions
               (To_String (Raw), Stripped, Conditions, Out_Error)
      then
         return False;
      end if;

      Raw := To_Unbounded_String (Trimmed (To_String (Stripped)));
      Out_Sel.Selector.Properties := Conditions;
      --  A property condition makes the block a state rule, the way a
      --  pseudo-class does: it is one selection among the rules a
      --  widget carries rather than the style it starts from.
      Out_Sel.Has_State :=
        Conditions /= Adi.Widget_Properties.No_Conditions;

      if Length (Raw) = 0 then
         return Skip
           (if Conditions /= Adi.Widget_Properties.No_Conditions
            then "wants a name before its property condition"
            else "is empty");
      end if;

      declare
         R : constant String := To_String (Raw);
      begin
         if R (R'First) = '.' then
            if R'Length = 1 then
               return Skip ("wants a name after '.'");
            end if;
            Out_Sel.Kind := Class_Selector;
            Raw := To_Unbounded_String (R (R'First + 1 .. R'Last));
         elsif R (R'First) = '#' then
            if R'Length = 1 then
               return Skip ("wants a name after '#'");
            end if;
            Out_Sel.Kind := Id_Selector;
            Raw := To_Unbounded_String (R (R'First + 1 .. R'Last));
         else
            Out_Sel.Kind := Tag_Selector;
         end if;
      end;

      declare
         R : constant String := To_String (Raw);
      begin
         Sep := Fix.Index (R, "::");
         if Sep > 0 then
            Base := To_Unbounded_String (Trimmed (R (R'First .. Sep - 1)));
            Part := To_Unbounded_String (Trimmed (R (Sep + 2 .. R'Last)));
         else
            Base := Raw;
         end if;
      end;

      if To_String (Base) = "" then
         return Skip ("wants a name before '::'");
      end if;

      Colon := Fix.Index (To_String (Base), ":");
      if Colon > 0 then
         declare
            B : constant String := To_String (Base);
         begin
            Widget_Pseudo := To_Unbounded_String (B (Colon .. B'Last));
            Base := To_Unbounded_String (Trimmed (B (B'First .. Colon - 1)));
         end;
      end if;

      if To_String (Base) = "" then
         return Skip ("wants a name before ':'");
      end if;

      Out_Sel.Name := To_Unbounded_String (Lower (To_String (Base)));
      Out_Sel.Part := Main_Part;

      if To_String (Part) /= "" then
         Colon := Fix.Index (To_String (Part), ":");
         if Colon > 0 then
            declare
               P : constant String := To_String (Part);
            begin
               Part_Pseudo := To_Unbounded_String (P (Colon .. P'Last));
               Part := To_Unbounded_String (Trimmed (P (P'First .. Colon - 1)));
            end;
         end if;

         if not Parse_Part (To_String (Part), Out_Sel.Part) then
            return Skip
              ("carries an unsupported part '"
               & Lower (Trimmed (To_String (Part))) & "'");
         end if;

         Part_Scope := Out_Sel.Part /= Main_Part;
      end if;

      if To_String (Widget_Pseudo) /= "" then
         Parse_Pseudo_List (To_String (Widget_Pseudo), False, Out_Sel.Selector, Out_Sel.Has_State);
      end if;

      if To_String (Part_Pseudo) /= "" then
         Parse_Pseudo_List (To_String (Part_Pseudo), Part_Scope, Out_Sel.Selector, Out_Sel.Has_State);
      end if;

      return True;
   end Parse_Selector;

   function Parse_Overflow_Value
     (Input     : String;
      Out_Value : out Overflow_Value) return Boolean
   is
      V : constant String := Lower (Trimmed (Input));
   begin
      if V = "visible" then
         Out_Value := Overflow_Visible;
      elsif V = "hidden" then
         Out_Value := Overflow_Hidden;
      elsif V = "scroll" then
         Out_Value := Overflow_Scroll;
      elsif V = "auto" then
         Out_Value := Overflow_Auto;
      elsif V = "clip" then
         Out_Value := Overflow_Clip;
      else
         return False;
      end if;

      return True;
   end Parse_Overflow_Value;

   --  Declaration names Apply_Property recognises. The chain below
   --  tests one of these rather than the name text.
   type Decl_Name is
     (Decl_Unknown,
      D_Align_Content,
      D_Align_Items,
      D_Align_Self,
      D_Background,
      D_Background_Color,
      D_Background_Image,
      D_Background_Position,
      D_Background_Repeat,
      D_Background_Size,
      D_Border,
      D_Border_Bottom,
      D_Border_Bottom_Color,
      D_Border_Bottom_Left_Radius,
      D_Border_Bottom_Right_Radius,
      D_Border_Bottom_Style,
      D_Border_Bottom_Width,
      D_Border_Collapse,
      D_Border_Spacing,
      D_Border_Color,
      D_Border_Left,
      D_Border_Left_Color,
      D_Border_Left_Style,
      D_Border_Left_Width,
      D_Border_Radius,
      D_Border_Right,
      D_Border_Right_Color,
      D_Border_Right_Style,
      D_Border_Right_Width,
      D_Border_Style,
      D_Border_Top,
      D_Border_Top_Color,
      D_Border_Top_Left_Radius,
      D_Border_Top_Right_Radius,
      D_Border_Top_Style,
      D_Border_Top_Width,
      D_Border_Width,
      D_Bottom,
      D_Box_Shadow,
      D_Box_Sizing,
      D_Caption_Side,
      D_Clear,
      D_Color,
      D_Column_Gap,
      D_Content,
      D_Cursor,
      D_Direction,
      D_Display,
      D_Fill,
      D_Fill_Opacity,
      D_Fill_Rule,
      D_Flex,
      D_Flex_Basis,
      D_Flex_Direction,
      D_Flex_Flow,
      D_Flex_Grow,
      D_Flex_Shrink,
      D_Flex_Wrap,
      D_Float,
      D_Font,
      D_Font_Family,
      D_Font_Size,
      D_Font_Style,
      D_Font_Weight,
      D_Gap,
      D_Grid,
      D_Grid_Area,
      D_Grid_Auto_Columns,
      D_Grid_Auto_Flow,
      D_Grid_Auto_Rows,
      D_Grid_Column,
      D_Grid_Column_End,
      D_Grid_Column_Gap,
      D_Grid_Column_Start,
      D_Grid_Gap,
      D_Grid_Row,
      D_Grid_Row_End,
      D_Grid_Row_Gap,
      D_Grid_Row_Start,
      D_Grid_Template,
      D_Grid_Template_Areas,
      D_Grid_Template_Columns,
      D_Grid_Template_Rows,
      D_Height,
      D_Inset,
      D_Justify_Content,
      D_Justify_Items,
      D_Justify_Self,
      D_Left,
      D_Line_Height,
      D_List_Style,
      D_List_Style_Image,
      D_List_Style_Position,
      D_List_Style_Type,
      D_Margin,
      D_Margin_Bottom,
      D_Margin_Left,
      D_Margin_Right,
      D_Margin_Top,
      D_Margin_Block, D_Margin_Block_End, D_Margin_Block_Start,
      D_Margin_Inline, D_Margin_Inline_End, D_Margin_Inline_Start,
      D_Mask_Image,
      D_Mask_Position,
      D_Mask_Size,
      D_Max_Height,
      D_Max_Width,
      D_Min_Height,
      D_Min_Width,
      D_Object_Fit,
      D_Object_Position,
      D_Opacity,
      D_Order,
      D_Outline,
      D_Outline_Color,
      D_Outline_Offset,
      D_Outline_Style,
      D_Outline_Width,
      D_Overflow,
      D_Overflow_Wrap,
      D_Overflow_X,
      D_Overflow_Y,
      D_Padding,
      D_Padding_Bottom,
      D_Padding_Left,
      D_Padding_Right,
      D_Padding_Top,
      D_Padding_Block, D_Padding_Block_End, D_Padding_Block_Start,
      D_Padding_Inline, D_Padding_Inline_End, D_Padding_Inline_Start,
      D_Place_Content,
      D_Place_Items,
      D_Place_Self,
      D_Position,
      D_Right,
      D_Row_Gap,
      D_Stroke,
      D_Stroke_Dasharray,
      D_Stroke_Dashoffset,
      D_Stroke_Linecap,
      D_Stroke_Linejoin,
      D_Stroke_Miterlimit,
      D_Stroke_Opacity,
      D_Stroke_Width,
      D_Text_Align,
      D_Text_Decoration, D_Text_Decoration_Color, D_Text_Decoration_Line,
      D_Text_Decoration_Style, D_Text_Decoration_Thickness,
      D_Text_Overflow,
      D_Text_Wrap_Mode,
      D_Top,
      D_Transform,
      D_Transition,
      D_Translate,
      D_Unicode_Bidi,
      D_Vertical_Align,
      D_Visibility,
      D_White_Space,
      D_Width,
      D_Word_Break,
      D_Word_Wrap,
      D_Z_Index);

   Max_Decl_Name : constant := 26;
   subtype Decl_Key is String (1 .. Max_Decl_Name);

   type Decl_Row is record
      Name : Decl_Key;
      Id   : Decl_Name;
   end record;

   --  Ordered by Name, which a space pad leaves as the order on the
   --  names themselves: no name character sorts below a space.
   Decl_Table : constant array (Positive range <>) of Decl_Row :=
     [
      ("align-content             ", D_Align_Content),
      ("align-items               ", D_Align_Items),
      ("align-self                ", D_Align_Self),
      ("background                ", D_Background),
      ("background-color          ", D_Background_Color),
      ("background-image          ", D_Background_Image),
      ("background-position       ", D_Background_Position),
      ("background-repeat         ", D_Background_Repeat),
      ("background-size           ", D_Background_Size),
      ("border                    ", D_Border),
      ("border-bottom             ", D_Border_Bottom),
      ("border-bottom-color       ", D_Border_Bottom_Color),
      ("border-bottom-left-radius ", D_Border_Bottom_Left_Radius),
      ("border-bottom-right-radius", D_Border_Bottom_Right_Radius),
      ("border-bottom-style       ", D_Border_Bottom_Style),
      ("border-bottom-width       ", D_Border_Bottom_Width),
      ("border-collapse           ", D_Border_Collapse),
      ("border-color              ", D_Border_Color),
      ("border-left               ", D_Border_Left),
      ("border-left-color         ", D_Border_Left_Color),
      ("border-left-style         ", D_Border_Left_Style),
      ("border-left-width         ", D_Border_Left_Width),
      ("border-radius             ", D_Border_Radius),
      ("border-right              ", D_Border_Right),
      ("border-right-color        ", D_Border_Right_Color),
      ("border-right-style        ", D_Border_Right_Style),
      ("border-right-width        ", D_Border_Right_Width),
      ("border-spacing            ", D_Border_Spacing),
      ("border-style              ", D_Border_Style),
      ("border-top                ", D_Border_Top),
      ("border-top-color          ", D_Border_Top_Color),
      ("border-top-left-radius    ", D_Border_Top_Left_Radius),
      ("border-top-right-radius   ", D_Border_Top_Right_Radius),
      ("border-top-style          ", D_Border_Top_Style),
      ("border-top-width          ", D_Border_Top_Width),
      ("border-width              ", D_Border_Width),
      ("bottom                    ", D_Bottom),
      ("box-shadow                ", D_Box_Shadow),
      ("box-sizing                ", D_Box_Sizing),
      ("caption-side              ", D_Caption_Side),
      ("clear                     ", D_Clear),
      ("color                     ", D_Color),
      ("column-gap                ", D_Column_Gap),
      ("content                   ", D_Content),
      ("cursor                    ", D_Cursor),
      ("direction                 ", D_Direction),
      ("display                   ", D_Display),
      ("fill                      ", D_Fill),
      ("fill-opacity              ", D_Fill_Opacity),
      ("fill-rule                 ", D_Fill_Rule),
      ("flex                      ", D_Flex),
      ("flex-basis                ", D_Flex_Basis),
      ("flex-direction            ", D_Flex_Direction),
      ("flex-flow                 ", D_Flex_Flow),
      ("flex-grow                 ", D_Flex_Grow),
      ("flex-shrink               ", D_Flex_Shrink),
      ("flex-wrap                 ", D_Flex_Wrap),
      ("float                     ", D_Float),
      ("font                      ", D_Font),
      ("font-family               ", D_Font_Family),
      ("font-size                 ", D_Font_Size),
      ("font-style                ", D_Font_Style),
      ("font-weight               ", D_Font_Weight),
      ("gap                       ", D_Gap),
      ("grid                      ", D_Grid),
      ("grid-area                 ", D_Grid_Area),
      ("grid-auto-columns         ", D_Grid_Auto_Columns),
      ("grid-auto-flow            ", D_Grid_Auto_Flow),
      ("grid-auto-rows            ", D_Grid_Auto_Rows),
      ("grid-column               ", D_Grid_Column),
      ("grid-column-end           ", D_Grid_Column_End),
      ("grid-column-gap           ", D_Grid_Column_Gap),
      ("grid-column-start         ", D_Grid_Column_Start),
      ("grid-gap                  ", D_Grid_Gap),
      ("grid-row                  ", D_Grid_Row),
      ("grid-row-end              ", D_Grid_Row_End),
      ("grid-row-gap              ", D_Grid_Row_Gap),
      ("grid-row-start            ", D_Grid_Row_Start),
      ("grid-template             ", D_Grid_Template),
      ("grid-template-areas       ", D_Grid_Template_Areas),
      ("grid-template-columns     ", D_Grid_Template_Columns),
      ("grid-template-rows        ", D_Grid_Template_Rows),
      ("height                    ", D_Height),
      ("inset                     ", D_Inset),
      ("justify-content           ", D_Justify_Content),
      ("justify-items             ", D_Justify_Items),
      ("justify-self              ", D_Justify_Self),
      ("left                      ", D_Left),
      ("line-height               ", D_Line_Height),
      ("list-style                ", D_List_Style),
      ("list-style-image          ", D_List_Style_Image),
      ("list-style-position       ", D_List_Style_Position),
      ("list-style-type           ", D_List_Style_Type),
      ("margin                    ", D_Margin),
      ("margin-block              ", D_Margin_Block),
      ("margin-block-end          ", D_Margin_Block_End),
      ("margin-block-start        ", D_Margin_Block_Start),
      ("margin-bottom             ", D_Margin_Bottom),
      ("margin-inline             ", D_Margin_Inline),
      ("margin-inline-end         ", D_Margin_Inline_End),
      ("margin-inline-start       ", D_Margin_Inline_Start),
      ("margin-left               ", D_Margin_Left),
      ("margin-right              ", D_Margin_Right),
      ("margin-top                ", D_Margin_Top),
      ("mask-image                ", D_Mask_Image),
      ("mask-position             ", D_Mask_Position),
      ("mask-size                 ", D_Mask_Size),
      ("max-height                ", D_Max_Height),
      ("max-width                 ", D_Max_Width),
      ("min-height                ", D_Min_Height),
      ("min-width                 ", D_Min_Width),
      ("object-fit                ", D_Object_Fit),
      ("object-position           ", D_Object_Position),
      ("opacity                   ", D_Opacity),
      ("order                     ", D_Order),
      ("outline                   ", D_Outline),
      ("outline-color             ", D_Outline_Color),
      ("outline-offset            ", D_Outline_Offset),
      ("outline-style             ", D_Outline_Style),
      ("outline-width             ", D_Outline_Width),
      ("overflow                  ", D_Overflow),
      ("overflow-wrap             ", D_Overflow_Wrap),
      ("overflow-x                ", D_Overflow_X),
      ("overflow-y                ", D_Overflow_Y),
      ("padding                   ", D_Padding),
      ("padding-block             ", D_Padding_Block),
      ("padding-block-end         ", D_Padding_Block_End),
      ("padding-block-start       ", D_Padding_Block_Start),
      ("padding-bottom            ", D_Padding_Bottom),
      ("padding-inline            ", D_Padding_Inline),
      ("padding-inline-end        ", D_Padding_Inline_End),
      ("padding-inline-start      ", D_Padding_Inline_Start),
      ("padding-left              ", D_Padding_Left),
      ("padding-right             ", D_Padding_Right),
      ("padding-top               ", D_Padding_Top),
      ("place-content             ", D_Place_Content),
      ("place-items               ", D_Place_Items),
      ("place-self                ", D_Place_Self),
      ("position                  ", D_Position),
      ("right                     ", D_Right),
      ("row-gap                   ", D_Row_Gap),
      ("stroke                    ", D_Stroke),
      ("stroke-dasharray          ", D_Stroke_Dasharray),
      ("stroke-dashoffset         ", D_Stroke_Dashoffset),
      ("stroke-linecap            ", D_Stroke_Linecap),
      ("stroke-linejoin           ", D_Stroke_Linejoin),
      ("stroke-miterlimit         ", D_Stroke_Miterlimit),
      ("stroke-opacity            ", D_Stroke_Opacity),
      ("stroke-width              ", D_Stroke_Width),
      ("text-align                ", D_Text_Align),
      ("text-decoration           ", D_Text_Decoration),
      ("text-decoration-color     ", D_Text_Decoration_Color),
      ("text-decoration-line      ", D_Text_Decoration_Line),
      ("text-decoration-style     ", D_Text_Decoration_Style),
      ("text-decoration-thickness ", D_Text_Decoration_Thickness),
      ("text-overflow             ", D_Text_Overflow),
      ("text-wrap-mode            ", D_Text_Wrap_Mode),
      ("top                       ", D_Top),
      ("transform                 ", D_Transform),
      ("transition                ", D_Transition),
      ("translate                 ", D_Translate),
      ("unicode-bidi              ", D_Unicode_Bidi),
      ("vertical-align            ", D_Vertical_Align),
      ("visibility                ", D_Visibility),
      ("white-space               ", D_White_Space),
      ("width                     ", D_Width),
      ("word-break                ", D_Word_Break),
      ("word-wrap                 ", D_Word_Wrap),
      ("z-index                   ", D_Z_Index)
     ];

   function Decl_Of (Name : String) return Decl_Name is
      Lo : Natural := Decl_Table'First;
      Hi : Natural := Decl_Table'Last;
   begin
      if Name'Length = 0 or else Name'Length > Max_Decl_Name then
         return Decl_Unknown;
      end if;

      declare
         K : Decl_Key := [others => ' '];
      begin
         K (1 .. Name'Length) := Name;

         while Lo <= Hi loop
            declare
               Mid : constant Positive := (Lo + Hi) / 2;
            begin
               if Decl_Table (Mid).Name = K then
                  return Decl_Table (Mid).Id;
               elsif Decl_Table (Mid).Name < K then
                  Lo := Mid + 1;
               else
                  Hi := Mid - 1;
               end if;
            end;
         end loop;
      end;

      return Decl_Unknown;
   end Decl_Of;

   --  Which of a property's values a longhand names: the edge or the
   --  corner at that literal's position, as Slot_Part numbers them.
   function Edge_Part (E : Edge) return Slot_Part is
     (Slot_Part (Edge'Pos (E)));

   function Corner_Part (K : Corner) return Slot_Part is
     (Slot_Part (Corner'Pos (K)));

   -------------------------------------------------
   --  The CSS-wide keywords
   -------------------------------------------------

   --  The colour vocabulary names `inherit` -- Default_Color is that
   --  entry -- so a declaration whose grammar reads a colour reads the
   --  keyword as one, and the CSS-wide arm answers for the rest.
   --  tools/css_to_ada.py draws the line at the same declarations,
   --  through the validators that call parse_color.
   Color_Reading : constant array (Decl_Name) of Boolean :=
     [D_Color | D_Background | D_Background_Color | D_Border_Color
      | D_Border_Top_Color | D_Border_Right_Color | D_Border_Bottom_Color
      | D_Border_Left_Color | D_Outline_Color
      | D_Border | D_Border_Top | D_Border_Right | D_Border_Bottom
      | D_Border_Left | D_Outline => True,
      others => False];

   --  One value a declaration name reaches: the property, and the part
   --  where the name is a longhand over a property whose values cascade
   --  separately.
   type Wide_Step is record
      Prop  : CSS_Property := CSS_Property'First;
      Part  : Slot_Part    := First_Part;
      Whole : Boolean      := True;
   end record;

   --  The widest are grid's six; grid-area takes five, grid-row and
   --  grid-column four.
   Max_Wide_Steps : constant := 6;

   type Wide_Step_List is array (1 .. Max_Wide_Steps) of Wide_Step;

   type Wide_Target is record
      Count : Natural := 0;
      Steps : Wide_Step_List;
   end record;

   function Whole_Of (P : CSS_Property) return Wide_Target is
     ((Count => 1, Steps => [1 => (P, First_Part, True), others => <>]));

   function Whole_Of (P1, P2 : CSS_Property) return Wide_Target is
     ((Count => 2,
       Steps => [1 => (P1, First_Part, True),
                 2 => (P2, First_Part, True),
                 others => <>]));

   function Whole_Of (P1, P2, P3 : CSS_Property) return Wide_Target is
     ((Count => 3,
       Steps => [1 => (P1, First_Part, True),
                 2 => (P2, First_Part, True),
                 3 => (P3, First_Part, True),
                 others => <>]));

   function Whole_Of (P1, P2, P3, P4 : CSS_Property) return Wide_Target is
     ((Count => 4,
       Steps => [1 => (P1, First_Part, True),
                 2 => (P2, First_Part, True),
                 3 => (P3, First_Part, True),
                 4 => (P4, First_Part, True),
                 others => <>]));

   function Whole_Of (P1, P2, P3, P4, P5 : CSS_Property) return Wide_Target is
     ((Count => 5,
       Steps => [1 => (P1, First_Part, True),
                 2 => (P2, First_Part, True),
                 3 => (P3, First_Part, True),
                 4 => (P4, First_Part, True),
                 5 => (P5, First_Part, True),
                 others => <>]));

   function Whole_Of (P1, P2, P3, P4, P5, P6 : CSS_Property) return Wide_Target is
     ((Count => 6,
       Steps => [1 => (P1, First_Part, True),
                 2 => (P2, First_Part, True),
                 3 => (P3, First_Part, True),
                 4 => (P4, First_Part, True),
                 5 => (P5, First_Part, True),
                 6 => (P6, First_Part, True)]));

   function Part_Of (P : CSS_Property; Part : Slot_Part) return Wide_Target is
     ((Count => 1, Steps => [1 => (P, Part, False), others => <>]));

   function Parts_Of (P : CSS_Property; Part_1, Part_2 : Slot_Part) return Wide_Target is
     ((Count => 2, Steps => [1 => (P, Part_1, False), 2 => (P, Part_2, False), others => <>]));

   --  A placement longhand: its numeric field, and its line.
   function Line_Of (P : CSS_Property; E : Grid_Line_Edge) return Wide_Target is
     ((Count => 2,
       Steps => [1 => (P, First_Part, True),
                 2 => (Prop_Grid_Area, Line_Part (E), False),
                 others => <>]));

   --  grid-row or grid-column: both numeric fields, and both lines.
   function Placement_Of (Start_Field, Span_Field : CSS_Property;
                          Start_Line, End_Line : Grid_Line_Edge) return Wide_Target is
     ((Count => 4,
       Steps => [1 => (Start_Field, First_Part, True),
                 2 => (Span_Field, First_Part, True),
                 3 => (Prop_Grid_Area, Line_Part (Start_Line), False),
                 4 => (Prop_Grid_Area, Line_Part (End_Line), False),
                 others => <>]));

   --  The three border groups at one edge, which is what a side
   --  shorthand covers.
   function Side_Of (E : Edge) return Wide_Target is
     ((Count => 3,
       Steps => [1 => (Prop_Border_Width, Edge_Part (E), False),
                 2 => (Prop_Border_Color, Edge_Part (E), False),
                 3 => (Prop_Border_Style, Edge_Part (E), False),
                 others => <>]));

   --  What a declaration name reaches, which is what a CSS-wide keyword
   --  needs and the value dispatch below spells out a value at a time.
   --  A shorthand names every property it fills, whatever a particular
   --  value of it happens to mention. parser_slots_test holds this
   --  against the keys it reads off the CSS vocabulary.
   function Wide_Target_Of (K : Decl_Name) return Wide_Target is
     (case K is
        when Decl_Unknown => (Count => 0, Steps => [others => <>]),

        when D_Align_Content   => Whole_Of (Prop_Align_Content),
        when D_Align_Items     => Whole_Of (Prop_Align_Items),
        when D_Align_Self      => Whole_Of (Prop_Align_Self),
        when D_Background | D_Background_Color =>
           Whole_Of (Prop_Background_Color),
        when D_Background_Image => Part_Of (Prop_Background_Image, First_Part),
        when D_Background_Position =>
           Part_Of (Prop_Background_Image, Geometry_Part (Layer_Position)),
        when D_Background_Repeat =>
           Part_Of (Prop_Background_Image, Geometry_Part (Layer_Repeat)),
        when D_Background_Size =>
           Part_Of (Prop_Background_Image, Geometry_Part (Layer_Size)),

        when D_Border =>
           Whole_Of (Prop_Border_Width, Prop_Border_Color,
                     Prop_Border_Style),
        when D_Border_Top    => Side_Of (Top),
        when D_Border_Right  => Side_Of (Right),
        when D_Border_Bottom => Side_Of (Bottom),
        when D_Border_Left   => Side_Of (Left),

        when D_Border_Collapse => Whole_Of (Prop_Border_Collapse),
        when D_Border_Spacing => Whole_Of (Prop_Border_Spacing),
        when D_Caption_Side  => Whole_Of (Prop_Caption_Side),
        when D_Overflow_Wrap | D_Word_Wrap | D_Word_Break => Whole_Of (Prop_Overflow_Wrap),
        when D_Border_Color  => Whole_Of (Prop_Border_Color),
        when D_Border_Top_Color =>
           Part_Of (Prop_Border_Color, Edge_Part (Top)),
        when D_Border_Right_Color =>
           Part_Of (Prop_Border_Color, Edge_Part (Right)),
        when D_Border_Bottom_Color =>
           Part_Of (Prop_Border_Color, Edge_Part (Bottom)),
        when D_Border_Left_Color =>
           Part_Of (Prop_Border_Color, Edge_Part (Left)),

        when D_Border_Style  => Whole_Of (Prop_Border_Style),
        when D_Border_Top_Style =>
           Part_Of (Prop_Border_Style, Edge_Part (Top)),
        when D_Border_Right_Style =>
           Part_Of (Prop_Border_Style, Edge_Part (Right)),
        when D_Border_Bottom_Style =>
           Part_Of (Prop_Border_Style, Edge_Part (Bottom)),
        when D_Border_Left_Style =>
           Part_Of (Prop_Border_Style, Edge_Part (Left)),

        when D_Border_Width  => Whole_Of (Prop_Border_Width),
        when D_Border_Top_Width =>
           Part_Of (Prop_Border_Width, Edge_Part (Top)),
        when D_Border_Right_Width =>
           Part_Of (Prop_Border_Width, Edge_Part (Right)),
        when D_Border_Bottom_Width =>
           Part_Of (Prop_Border_Width, Edge_Part (Bottom)),
        when D_Border_Left_Width =>
           Part_Of (Prop_Border_Width, Edge_Part (Left)),

        when D_Border_Radius => Whole_Of (Prop_Border_Radius),
        when D_Border_Top_Left_Radius =>
           Part_Of (Prop_Border_Radius, Corner_Part (Top_Left)),
        when D_Border_Top_Right_Radius =>
           Part_Of (Prop_Border_Radius, Corner_Part (Top_Right)),
        when D_Border_Bottom_Right_Radius =>
           Part_Of (Prop_Border_Radius, Corner_Part (Bottom_Right)),
        when D_Border_Bottom_Left_Radius =>
           Part_Of (Prop_Border_Radius, Corner_Part (Bottom_Left)),

        when D_Bottom          => Whole_Of (Prop_Bottom),
        when D_Box_Shadow      => Whole_Of (Prop_Box_Shadow),
        when D_Box_Sizing      => Whole_Of (Prop_Box_Sizing),
        when D_Color           => Whole_Of (Prop_Color),
        when D_Column_Gap | D_Grid_Column_Gap => Part_Of (Prop_Gap, Gap_Column_Part),
        when D_Row_Gap | D_Grid_Row_Gap       => Part_Of (Prop_Gap, Gap_Row_Part),
        when D_Gap | D_Grid_Gap               => Whole_Of (Prop_Gap),
        when D_Grid_Column_Start => Line_Of (Prop_Grid_Column, Column_Start_Line),
        when D_Grid_Column_End   => Line_Of (Prop_Grid_Column_Span, Column_End_Line),
        when D_Grid_Row_Start    => Line_Of (Prop_Grid_Row, Row_Start_Line),
        when D_Grid_Row_End      => Line_Of (Prop_Grid_Row_Span, Row_End_Line),
        when D_Cursor          => Whole_Of (Prop_Cursor),
        when D_Direction       => Whole_Of (Prop_Direction),
        when D_Display         => Whole_Of (Prop_Display),
        when D_Float           => Whole_Of (Prop_Float),
        when D_Clear           => Whole_Of (Prop_Clear),
        when D_Content         => Whole_Of (Prop_Content),
        when D_Mask_Image      => Whole_Of (Prop_Mask_Image),
        when D_Mask_Size       => Whole_Of (Prop_Mask_Size),
        when D_Mask_Position   => Whole_Of (Prop_Mask_Position),
        when D_Fill            => Whole_Of (Prop_Fill),
        when D_Fill_Opacity    => Whole_Of (Prop_Fill_Opacity),
        when D_Fill_Rule       => Whole_Of (Prop_Fill_Rule),
        when D_Flex            =>
           Whole_Of (Prop_Flex_Grow, Prop_Flex_Shrink, Prop_Flex_Basis),
        when D_Flex_Basis      => Whole_Of (Prop_Flex_Basis),
        when D_Flex_Direction  => Whole_Of (Prop_Flex_Direction),
        when D_Flex_Flow       => Whole_Of (Prop_Flex_Direction, Prop_Flex_Wrap),
        when D_Flex_Grow       => Whole_Of (Prop_Flex_Grow),
        when D_Flex_Shrink     => Whole_Of (Prop_Flex_Shrink),
        when D_Flex_Wrap       => Whole_Of (Prop_Flex_Wrap),
        when D_Font            => Whole_Of (Prop_Font_Style, Prop_Font_Weight, Prop_Font_Size,
                                            Prop_Line_Height, Prop_Font_Family),
        when D_Font_Family     => Whole_Of (Prop_Font_Family),
        when D_Font_Size       => Whole_Of (Prop_Font_Size),
        when D_Font_Style      => Whole_Of (Prop_Font_Style),
        when D_Font_Weight     => Whole_Of (Prop_Font_Weight),
        when D_Grid_Column     =>
           Placement_Of (Prop_Grid_Column, Prop_Grid_Column_Span,
                         Column_Start_Line, Column_End_Line),
        when D_Grid_Row        =>
           Placement_Of (Prop_Grid_Row, Prop_Grid_Row_Span,
                         Row_Start_Line, Row_End_Line),
        when D_Grid_Area       =>
           Whole_Of (Prop_Grid_Area, Prop_Grid_Row, Prop_Grid_Column,
                     Prop_Grid_Row_Span, Prop_Grid_Column_Span),
        when D_Grid            =>
           Whole_Of (Prop_Grid_Rows, Prop_Grid_Columns, Prop_Grid_Template_Areas,
                     Prop_Grid_Auto_Rows, Prop_Grid_Auto_Columns, Prop_Grid_Auto_Flow),
        when D_Grid_Auto_Columns => Whole_Of (Prop_Grid_Auto_Columns),
        when D_Grid_Auto_Flow    => Whole_Of (Prop_Grid_Auto_Flow),
        when D_Grid_Auto_Rows    => Whole_Of (Prop_Grid_Auto_Rows),
        when D_Grid_Template   =>
           Whole_Of (Prop_Grid_Rows, Prop_Grid_Columns, Prop_Grid_Template_Areas),
        when D_Grid_Template_Areas => Whole_Of (Prop_Grid_Template_Areas),
        when D_Grid_Template_Columns => Whole_Of (Prop_Grid_Columns),
        when D_Grid_Template_Rows    => Whole_Of (Prop_Grid_Rows),
        when D_Height          => Whole_Of (Prop_Height),
        when D_Inset           => Whole_Of (Prop_Top, Prop_Right, Prop_Bottom, Prop_Left),
        when D_Justify_Content => Whole_Of (Prop_Justify_Content),
        when D_Justify_Items   => Whole_Of (Prop_Justify_Items),
        when D_Justify_Self    => Whole_Of (Prop_Justify_Self),
        when D_Place_Content   => Whole_Of (Prop_Align_Content, Prop_Justify_Content),
        when D_Place_Items     => Whole_Of (Prop_Align_Items, Prop_Justify_Items),
        when D_Place_Self      => Whole_Of (Prop_Align_Self, Prop_Justify_Self),
        when D_Left            => Whole_Of (Prop_Left),
        when D_Line_Height     => Whole_Of (Prop_Line_Height),
        when D_List_Style =>
           Whole_Of (Prop_List_Style_Type, Prop_List_Style_Image,
                     Prop_List_Style_Position),
        when D_List_Style_Image    => Whole_Of (Prop_List_Style_Image),
        when D_List_Style_Position => Whole_Of (Prop_List_Style_Position),
        when D_List_Style_Type     => Whole_Of (Prop_List_Style_Type),

        when D_Margin        => Whole_Of (Prop_Margin),
        when D_Margin_Block_Start  => Part_Of (Prop_Margin, Edge_Part (Top)),
        when D_Margin_Block_End    => Part_Of (Prop_Margin, Edge_Part (Bottom)),
        when D_Margin_Inline_Start => Part_Of (Prop_Margin, Edge_Part (Left)),
        when D_Margin_Inline_End   => Part_Of (Prop_Margin, Edge_Part (Right)),
        when D_Margin_Block        => Parts_Of (Prop_Margin, Edge_Part (Top), Edge_Part (Bottom)),
        when D_Margin_Inline       => Parts_Of (Prop_Margin, Edge_Part (Left), Edge_Part (Right)),
        when D_Margin_Top    => Part_Of (Prop_Margin, Edge_Part (Top)),
        when D_Margin_Right  => Part_Of (Prop_Margin, Edge_Part (Right)),
        when D_Margin_Bottom => Part_Of (Prop_Margin, Edge_Part (Bottom)),
        when D_Margin_Left   => Part_Of (Prop_Margin, Edge_Part (Left)),

        when D_Max_Height      => Whole_Of (Prop_Max_Height),
        when D_Max_Width       => Whole_Of (Prop_Max_Width),
        when D_Min_Height      => Whole_Of (Prop_Min_Height),
        when D_Min_Width       => Whole_Of (Prop_Min_Width),
        when D_Object_Fit      => Whole_Of (Prop_Object_Fit),
        when D_Object_Position => Whole_Of (Prop_Object_Position),
        when D_Opacity         => Whole_Of (Prop_Opacity),
        when D_Order           => Whole_Of (Prop_Order),

        when D_Outline =>
           Whole_Of (Prop_Outline_Width, Prop_Outline_Color,
                     Prop_Outline_Style),
        when D_Outline_Color  => Whole_Of (Prop_Outline_Color),
        when D_Outline_Offset => Whole_Of (Prop_Outline_Offset),
        when D_Outline_Style  => Whole_Of (Prop_Outline_Style),
        when D_Outline_Width  => Whole_Of (Prop_Outline_Width),

        when D_Overflow   => Whole_Of (Prop_Overflow),
        when D_Overflow_X => Whole_Of (Prop_Overflow_X),
        when D_Overflow_Y => Whole_Of (Prop_Overflow_Y),

        when D_Padding        => Whole_Of (Prop_Padding),
        when D_Padding_Block_Start  => Part_Of (Prop_Padding, Edge_Part (Top)),
        when D_Padding_Block_End    => Part_Of (Prop_Padding, Edge_Part (Bottom)),
        when D_Padding_Inline_Start => Part_Of (Prop_Padding, Edge_Part (Left)),
        when D_Padding_Inline_End   => Part_Of (Prop_Padding, Edge_Part (Right)),
        when D_Padding_Block        => Parts_Of (Prop_Padding, Edge_Part (Top), Edge_Part (Bottom)),
        when D_Padding_Inline       => Parts_Of (Prop_Padding, Edge_Part (Left), Edge_Part (Right)),
        when D_Padding_Top    => Part_Of (Prop_Padding, Edge_Part (Top)),
        when D_Padding_Right  => Part_Of (Prop_Padding, Edge_Part (Right)),
        when D_Padding_Bottom => Part_Of (Prop_Padding, Edge_Part (Bottom)),
        when D_Padding_Left   => Part_Of (Prop_Padding, Edge_Part (Left)),

        when D_Position        => Whole_Of (Prop_Position),
        when D_Right           => Whole_Of (Prop_Right),
        when D_Stroke            => Whole_Of (Prop_Stroke),
        when D_Stroke_Dasharray  => Whole_Of (Prop_Stroke_Dasharray),
        when D_Stroke_Dashoffset => Whole_Of (Prop_Stroke_Dashoffset),
        when D_Stroke_Linecap    => Whole_Of (Prop_Stroke_Linecap),
        when D_Stroke_Linejoin   => Whole_Of (Prop_Stroke_Linejoin),
        when D_Stroke_Miterlimit => Whole_Of (Prop_Stroke_Miterlimit),
        when D_Stroke_Opacity    => Whole_Of (Prop_Stroke_Opacity),
        when D_Stroke_Width      => Whole_Of (Prop_Stroke_Width),
        when D_Text_Align      => Whole_Of (Prop_Text_Align),
        --  In a widget sheet; Read_Text_Decoration has a document's.
        when D_Text_Decoration | D_Text_Decoration_Line => Whole_Of (Prop_Text_Decoration),
        when D_Text_Decoration_Color =>
           Part_Of (Prop_Text_Decoration, Decoration_Color_Part),
        when D_Text_Decoration_Style =>
           Part_Of (Prop_Text_Decoration, Decoration_Style_Part),
        when D_Text_Decoration_Thickness =>
           Part_Of (Prop_Text_Decoration, Decoration_Thickness_Part),
        when D_Text_Overflow   => Whole_Of (Prop_Text_Overflow),
        when D_Text_Wrap_Mode  => Whole_Of (Prop_Text_Wrap_Mode),
        when D_Top             => Whole_Of (Prop_Top),
        when D_Transform       => Part_Of (Prop_Transform, First_Part),
        when D_Transition      => Whole_Of (Prop_Transition),
        when D_Translate       => Part_Of (Prop_Transform, Translate_Part),
        when D_Unicode_Bidi    => Whole_Of (Prop_Unicode_Bidi),
        when D_Vertical_Align  => Whole_Of (Prop_Vertical_Align),
        when D_Visibility      => Whole_Of (Prop_Visibility),
        when D_White_Space     => Whole_Of (Prop_White_Space),
        when D_Width           => Whole_Of (Prop_Width),
        when D_Z_Index         => Whole_Of (Prop_Z_Index));

   --  Whether `unset` means `inherit` here, which it does for a
   --  property Inherit_From carries from a widget into its parts, or a
   --  document's element takes from its parent. A
   --  shorthand answers for the whole declaration, so one such property
   --  among the ones it fills is enough.
   function Inherits (T : Wide_Target) return Boolean is
     (for some I in 1 .. T.Count =>
        (if Document_Sheet then Document_Inherited_Properties (T.Steps (I).Prop)
         else Inheritable_Properties (T.Steps (I).Prop)));

   --  In a document, Value has all T names take the parent's values, as
   --  if no rule named them: `inherit`, and `unset` where it is that.
   --  Only the cascade, which has the rules beneath, can say so: a block
   --  holding one is left to it (Rule.Pending). A colour's `inherit` is
   --  a value of its own (Color_Reading).
   function Takes_Parents (K : Decl_Name; T : Wide_Target; Value : String) return Boolean is
     (Document_Sheet
      and then (Value = "unset" or else (Value = "inherit" and then not Color_Reading (K)))
      and then (for all I in 1 .. T.Count => Document_Inherited_Properties (T.Steps (I).Prop)));

   --  The last declaration read is one (Takes_Parents).
   Declaration_Waits : Boolean := False;

   procedure Read_Declaration (Slots    : in out Rule_Slots;
                               Selector : String;
                               Name     : String;
                               Value    : String) is
      P : constant String := Lower (Trimmed (Name));
      Key : constant Decl_Name := Decl_Of (P);
      V : constant String := Trimmed (Value);
      LV : constant String := Lower (V);
      CVal : Color_Value;
      LVal : Parsed_Length;
      Box  : CSS_Box_Value;
      BW   : Border_Width_Value;
      BR   : Border_Radius_Value;
      SVal : Size_Value;
      Shadow_Val : Box_Shadow_Value;
      List_Type_Val : List_Style_Type_Value;
      List_Image_Val : List_Style_Image_Value;
      List_Position_Val : List_Style_Position_Value;
      List_Type_Set : Boolean := False;
      List_Image_Set : Boolean := False;
      List_Position_Set : Boolean := False;
      URI_Text : Unbounded_String;
      Object_Pos_Val : Object_Position_Value;
      Ls : Length_Vectors.Vector;
      F : Float;
      I : Integer;
      Overflow_Val : Overflow_Value;
      Border_Side  : Border_Style_Kind;
      Has_Border_Width : Boolean := False;
      Has_Border_Style : Boolean := False;
      Has_Border_Color : Boolean := False;
      Border_All_Read  : Boolean := True;
      Border_Width_Val : Parsed_Length;
      Border_Color_Val : Color_Value;

      --  The declaration's value reaching the rule set: at the whole
      --  property, or at one of the parts a property whose values
      --  cascade separately carries.
      procedure Take (Prop : CSS_Property; R : Value_Ref);
      procedure Take (Prop : CSS_Property; Part : Slot_Part; R : Value_Ref);

      procedure Take (Prop : CSS_Property; R : Value_Ref) is
      begin
         Apply_Property (Slots, Prop, R);
      end Take;

      procedure Take (Prop : CSS_Property; Part : Slot_Part; R : Value_Ref) is
      begin
         Apply_Property (Slots, Prop, Part, R);
      end Take;

      --  Every branch below ends on this where its grammar rejects the
      --  text, which is what tools/css_to_ada.py answers with an
      --  invalid-property-value diagnostic. A branch reaches it once:
      --  the shorthands that fill several properties report the whole
      --  declaration rather than each part they could fill.
      procedure Bad_Value is
      begin
         Invalid_Declarations := Invalid_Declarations + 1;
         Report
           ("css: invalid value '" & Shown (V) & "' for '" & Shown (P) & "' in '"
            & Shown (Selector) & "'; the declaration is dropped");
      end Bad_Value;

      --  The placement lines Edges names, as V gives them, each taken
      --  as its part of grid-area; False where V is not a value for
      --  them, or names a line past Max_Grid_Line_Values.
      function Take_Lines (Edges : Line_Choice) return Boolean is
         Lines : Line_Values;
      begin
         if not Parse_Placement (Edges, V, Lines)
           or else (for some E in Grid_Line_Edge =>
                      Edges (E) and then not Line_Fits (Lines (E)))
         then
            return False;
         end if;
         for E in Grid_Line_Edge loop
            if Edges (E) then
               Take (Prop_Grid_Area, Line_Part (E), Intern (Lines (E)));
            end if;
         end loop;
         return True;
      end Take_Lines;

      --  The declarations that name tracks. A shorthand sets every value
      --  it covers, what V leaves out to its initial value.
      procedure Read_Grid_Tracks with No_Inline;

      procedure Read_Grid_Tracks is
         G : Grid_Parts;

         procedure Take_Columns is
         begin
            Take (Prop_Grid_Columns, Tracks_Part, Intern (Tracks_Id (G.Columns.List)));
            Take (Prop_Grid_Columns, First_Part, Intern (Grid_Columns_Value (G.Columns.Count)));
         end Take_Columns;

         procedure Take_Rows is
         begin
            Take (Prop_Grid_Rows, Tracks_Part, Intern (Tracks_Id (G.Rows.List)));
            Take (Prop_Grid_Rows, First_Part, Intern (Grid_Rows_Value (G.Rows.Count)));
         end Take_Rows;

         function Read return Boolean is
           (case Key is
               when D_Grid_Template_Columns => Parse_Tracks (V, For_Columns, G.Columns),
               when D_Grid_Template_Rows    => Parse_Tracks (V, For_Rows, G.Rows),
               when D_Grid_Auto_Columns     => Parse_Tracks (V, For_Auto_Tracks, G.Auto_Columns),
               when D_Grid_Auto_Rows        => Parse_Tracks (V, For_Auto_Tracks, G.Auto_Rows),
               when D_Grid_Template         => Parse_Grid_Template (V, G),
               when others                  => Parse_Grid (V, G));
      begin
         if not Read then
            Bad_Value;
            return;
         end if;
         if Key in D_Grid | D_Grid_Template | D_Grid_Template_Rows then
            Take_Rows;
         end if;
         if Key in D_Grid | D_Grid_Template | D_Grid_Template_Columns then
            Take_Columns;
         end if;
         if Key in D_Grid | D_Grid_Template then
            Take (Prop_Grid_Template_Areas, Intern (G.Areas));
         end if;
         if Key in D_Grid | D_Grid_Auto_Rows then
            Take (Prop_Grid_Auto_Rows, Intern (Tracks_Id (G.Auto_Rows.List)));
         end if;
         if Key in D_Grid | D_Grid_Auto_Columns then
            Take (Prop_Grid_Auto_Columns, Intern (Tracks_Id (G.Auto_Columns.List)));
         end if;
         if Key = D_Grid then
            Take (Prop_Grid_Auto_Flow, Intern (G.Flow));
         end if;
      end Read_Grid_Tracks;

      --  font (CSS Fonts 4 2.8): [ style || small-caps || weight ||
      --  width ]? size [ / line-height ]? family-list, or a system font
      --  keyword. A longhand the value omits is reset to its initial
      --  value. small-caps and a width keyword are read and not laid
      --  out, Adi having no font-variant or font-width; a system font is
      --  system-ui at the initial values.
      procedure Read_Font_Shorthand is
         Style       : Font_Style_Value := Style_Normal;
         Weight      : Font_Weight_Value := Weight_Normal;
         Size        : Length_Value;
         LH          : Line_Height_Value := Normal_Line_Height;
         Has_Style, Has_Weight, Has_Variant, Has_Width, Has_LH : Boolean := False;
         Normals     : Natural := 0;
         I           : Positive := V'First;
         Bad         : Boolean := False;

         --  The next token: from I to the white space after it, outside
         --  quotes and parentheses.
         function Token_End (From : Positive) return Natural is
            K     : Natural := From;
            Depth : Natural := 0;
            Quote : Character := ASCII.NUL;
         begin
            while K <= V'Last loop
               declare
                  C : constant Character := V (K);
               begin
                  if Quote /= ASCII.NUL then
                     if C = Quote then
                        Quote := ASCII.NUL;
                     end if;
                  elsif C in '"' | ''' then
                     Quote := C;
                  elsif C = '(' then
                     Depth := Depth + 1;
                  elsif C = ')' and then Depth > 0 then
                     Depth := Depth - 1;
                  elsif Depth = 0 and then Is_Whitespace (C) then
                     exit;
                  end if;
               end;
               K := K + 1;
            end loop;
            return K - 1;
         end Token_End;

         procedure Skip_Space is
         begin
            while I <= V'Last and then Is_Whitespace (V (I)) loop
               I := I + 1;
            end loop;
         end Skip_Space;
      begin
         if Is_System_Font (LV) then
            Take (Prop_Font_Family, Intern (Set_Font_Family ("system-ui").Value));
            Clear_Property (Slots, Prop_Font_Style);
            Clear_Property (Slots, Prop_Font_Weight);
            Clear_Property (Slots, Prop_Font_Size);
            Clear_Property (Slots, Prop_Line_Height);
            return;
         end if;

         --  The keywords before the size, four at most, each kind once.
         loop
            Skip_Space;
            exit when I > V'Last;
            declare
               Last : constant Natural := Token_End (I);
               T    : constant String := Lower (V (I .. Last));
               W    : Font_Weight_Value;
            begin
               if T = "normal" then
                  Normals := Normals + 1;
               elsif T in "italic" | "oblique" and then not Has_Style then
                  Has_Style := True;
                  Style := (if T = "italic" then Style_Italic else Style_Oblique);
                  if T = "oblique" then
                     declare
                        Next : Positive := Last + 1;
                     begin
                        while Next <= V'Last and then Is_Whitespace (V (Next)) loop
                           Next := Next + 1;
                        end loop;
                        if Next <= V'Last and then Is_Oblique_Angle (V (Next .. Token_End (Next))) then
                           I := Token_End (Next) + 1;
                           goto Counted;
                        end if;
                     end;
                  end if;
               elsif T = "small-caps" and then not Has_Variant then
                  Has_Variant := True;
               elsif Is_Font_Width_Keyword (T) and then not Has_Width then
                  Has_Width := True;
               elsif not Has_Weight and then Parse_Font_Weight (T, W)
                 and then T not in "thin" | "extra-light" | "ultralight" | "light" | "medium"
                                 | "semi-bold" | "semibold" | "extra-bold" | "extrabold" | "black"
               then
                  Has_Weight := True;
                  Weight := W;
               else
                  exit;
               end if;
               I := Last + 1;
               <<Counted>>
               if Normals + Boolean'Pos (Has_Style) + Boolean'Pos (Has_Variant)
                  + Boolean'Pos (Has_Width) + Boolean'Pos (Has_Weight) > 4
               then
                  Bad := True;
                  exit;
               end if;
            end;
         end loop;

         --  The size, with a line height after a "/".
         Skip_Space;
         if Bad or else I > V'Last then
            Bad_Value;
            return;
         end if;
         declare
            Last  : constant Natural := Token_End (I);
            Slash : constant Natural := Fix.Index (V (I .. Last), "/");
         begin
            if not Parse_Font_Size (V (I .. (if Slash > 0 then Slash - 1 else Last)), Size) then
               Bad_Value;
               return;
            end if;
            I := (if Slash > 0 then Slash else Last + 1);
         end;
         Skip_Space;
         if I <= V'Last and then V (I) = '/' then
            I := I + 1;
            Skip_Space;
            declare
               Last : constant Natural := (if I <= V'Last then Token_End (I) else V'Last);
            begin
               if I > V'Last or else not Parse_Line_Height (V (I .. Last), LH) then
                  Bad_Value;
                  return;
               end if;
               Has_LH := True;
               I := Last + 1;
            end;
            Skip_Space;
         end if;

         --  The family list, the rest of the value.
         if I > V'Last or else not Is_Font_Family_List (V (I .. V'Last)) then
            Bad_Value;
            return;
         elsif not Fits_In_Style (V (I .. V'Last)) then
            return;
         end if;

         if Has_Style then
            Take (Prop_Font_Style, Intern (Style));
         else
            Clear_Property (Slots, Prop_Font_Style);
         end if;
         if Has_Weight then
            Take (Prop_Font_Weight, Intern (Weight));
         else
            Clear_Property (Slots, Prop_Font_Weight);
         end if;
         Take (Prop_Font_Size, Intern (Size));
         if Has_LH then
            Take (Prop_Line_Height, Intern (LH));
         else
            Clear_Property (Slots, Prop_Line_Height);
         end if;
         declare
            Family : constant Opt_Font.Optional := Set_Font_Family (V (I .. V'Last));
         begin
            if Opt_Font.Is_Set (Family) then
               Take (Prop_Font_Family, Intern (Family.Value));
            end if;
         end;
      end Read_Font_Shorthand;

      --  Layers' values for one longhand, a list of one image as the
      --  image itself, of one initial value as no list.
      procedure Take_List (Layers : Layer_Vectors.Vector; K : Background_Longhand) is
         List : Background_Layers_Id := No_Background_Layers;
      begin
         if K = Layer_Image and then Layers.Length = 1 then
            Take (Prop_Background_Image, First_Part, Intern (Layers (1).Image));
            return;
         end if;
         for L of reverse Layers loop
            exit when Layers.Length = 1 and then L = (others => <>);
            List := Background_Layers
              (case K is
                  when Layer_Image    => (Image => L.Image, Next => List, others => <>),
                  when Layer_Position => (Position => L.Position, Next => List, others => <>),
                  when Layer_Size     => (Size => L.Size, Next => List, others => <>),
                  when Layer_Repeat   =>
                    (Repeat_X => L.Repeat_X, Repeat_Y => L.Repeat_Y, Next => List, others => <>));
         end loop;
         Take (Prop_Background_Image, Geometry_Part (K),
               (if K = Layer_Image
                then Intern (Background_Image_Value'(Kind => Layered_Images, Layers => List))
                else Intern (List)));
      end Take_List;

      procedure Read_Background_Longhand (K : Background_Longhand) is
         Tokens : Token_Vectors.Vector;
         Layers : Layer_Vectors.Vector;
      begin
         --  A widget paints one image.
         if Document_Sheet then
            Split_Comma_Tokens (V, Tokens, Empty_Parts => True);
         else
            Tokens.Append (To_Unbounded_String (V));
         end if;
         for Tok of Tokens loop
            declare
               Text : constant String := To_String (Tok);
               L    : Background_Layer;
            begin
               if not (case K is
                          when Layer_Image    => Parse_Layer_Image (Text, L.Image),
                          when Layer_Position => Parse_Layer_Position (Text, L.Position),
                          when Layer_Size     => Parse_Layer_Size (Text, L.Size),
                          when Layer_Repeat   => Parse_Layer_Repeat (Text, L.Repeat_X, L.Repeat_Y))
               then
                  Bad_Value;
                  return;
               end if;
               Layers.Append (L);
            end;
         end loop;
         Take_List (Layers, K);
      end Read_Background_Longhand;

      --  background in a document: every longhand set, those the value
      --  omits to their initial values.
      procedure Read_Background is
         Tokens    : Token_Vectors.Vector;
         Layers    : Layer_Vectors.Vector;
         Color     : Color_Value := C (Transparent);
         Has_Color : Boolean := False;
      begin
         Split_Comma_Tokens
           ((if LV in "initial" | "unset" | "inherit" then "none" else V), Tokens,
            Empty_Parts => True);
         for Tok of Tokens loop
            declare
               L : Background_Layer;
            begin
               if Has_Color or else not Parse_Background_Layer (To_String (Tok), L, Color, Has_Color)
               then
                  Bad_Value;
                  return;
               end if;
               Layers.Append (L);
            end;
         end loop;
         --  Of what is above, the color alone is inherited.
         if LV = "inherit" and then not Parse_Color (V, Color) then
            Bad_Value;
            return;
         end if;
         Take (Prop_Background_Color, Intern (Color));
         for K in Background_Longhand loop
            Take_List (Layers, K);
         end loop;
      end Read_Background;

      --  A value only a document lays out, in a widget stylesheet.
      procedure Widget_Refused is
      begin
         Invalid_Declarations := Invalid_Declarations + 1;
         Report
           ("css: '" & Shown (P) & ": " & Shown (V) & "' in '" & Shown (Selector)
            & "' is laid out by the HTML view only; a widget stylesheet drops it");
      end Widget_Refused;

      --  text-decoration and its longhands (CSS Text Decoration 3, 2;
      --  the thickness, 4): each longhand the name covers set, those the
      --  value omits to their initial values. A widget carries the line
      --  alone.
      procedure Read_Text_Decoration is
         Covers : constant array (Slot_Part) of Boolean :=
           [First_Part                => Key in D_Text_Decoration | D_Text_Decoration_Line,
            Decoration_Color_Part     => Key in D_Text_Decoration | D_Text_Decoration_Color,
            Decoration_Style_Part     => Key in D_Text_Decoration | D_Text_Decoration_Style,
            Decoration_Thickness_Part =>
              Key in D_Text_Decoration | D_Text_Decoration_Thickness];
         Tokens    : Token_Vectors.Vector;
         Has       : array (Slot_Part) of Boolean := [others => False];
         Lines     : Natural := 0;
         None      : Boolean := False;
         Blinks    : Boolean := False;
         Style     : Text_Decoration_Style_Value := Decoration_Solid;
         Color     : Color_Value;
         Thickness : Decoration_Thickness_Value;

         --  Whether Tok, in lower case, is a line, which none is alone
         --  among and each other may be once.
         function Is_Line (Tok : String) return Boolean is
            Line : constant Natural :=
              (if Tok = "underline" then Text_Decoration_Value'Pos (Decoration_Underline)
               elsif Tok = "overline" then Text_Decoration_Value'Pos (Decoration_Overline)
               elsif Tok = "line-through"
               then Text_Decoration_Value'Pos (Decoration_Line_Through)
               else 0);
         begin
            if None or else (Tok = "none" and then (Lines > 0 or else Blinks))
              or else (Line > 0 and then Lines / Line mod 2 = 1)
              or else (Tok = "blink" and then Blinks)
            then
               return False;
            end if;
            None := Tok = "none";
            Blinks := Blinks or else Tok = "blink";
            Lines := Lines + Line;
            return None or else Line > 0 or else Tok = "blink";
         end Is_Line;

         function Is_Style (Tok : String) return Boolean is
         begin
            Style :=
              (if Tok = "double" then Decoration_Double
               elsif Tok = "dotted" then Decoration_Dotted
               elsif Tok = "dashed" then Decoration_Dashed
               elsif Tok = "wavy" then Decoration_Wavy
               else Decoration_Solid);
            return Tok = "solid" or else Style /= Decoration_Solid;
         end Is_Style;

         function Is_Thickness (Tok : String) return Boolean is
         begin
            if Tok in "auto" | "from-font" then
               return True;
            elsif Parse_Length (Tok, LVal) then
               Thickness := (Thickness_Length, To_Length (LVal));
               return True;
            end if;
            return False;
         end Is_Thickness;

         procedure Take_Part (Part : Slot_Part; Given : Boolean; R : Value_Ref) is
         begin
            if not Covers (Part) or else (Part /= First_Part and then not Document_Sheet) then
               return;
            elsif Given then
               Take (Prop_Text_Decoration, Part, R);
            else
               Clear_Property (Slots, Prop_Text_Decoration, Part);
            end if;
         end Take_Part;
      begin
         if LV = "inherit" then
            Take_Part (First_Part, True, Intern (Inherit_Decoration));
            Take_Part (Decoration_Color_Part, True, Intern (C (Inherit)));
            Take_Part (Decoration_Style_Part, True, Intern (Inherit_Decoration_Style));
            Take_Part (Decoration_Thickness_Part, True,
                       Intern (Decoration_Thickness_Value'(Kind => Thickness_Inherit)));
            return;
         elsif LV not in "initial" | "unset" then
            Split_Whitespace_Tokens (V, Tokens);
            for T of Tokens loop
               declare
                  Tok : constant String := Lower (To_String (T));
               begin
                  if Covers (First_Part) and then Is_Line (Tok) then
                     Has (First_Part) := True;
                  elsif Covers (Decoration_Style_Part) and then not Has (Decoration_Style_Part)
                    and then Is_Style (Tok)
                  then
                     Has (Decoration_Style_Part) := True;
                  elsif Covers (Decoration_Thickness_Part)
                    and then not Has (Decoration_Thickness_Part)
                    and then Is_Thickness (Tok)
                  then
                     Has (Decoration_Thickness_Part) := True;
                  elsif Covers (Decoration_Color_Part) and then not Has (Decoration_Color_Part)
                    and then Tok /= "inherit" and then Parse_Color (Tok, Color)
                  then
                     Has (Decoration_Color_Part) := True;
                  else
                     Bad_Value;
                     return;
                  end if;
               end;
            end loop;
            if Tokens.Is_Empty then
               Bad_Value;
               return;
            elsif not Document_Sheet
              and then (for some P in Slot_Part => P /= First_Part and then Has (P))
            then
               Widget_Refused;
               return;
            end if;
         end if;
         Take_Part (First_Part, Has (First_Part), Intern (Text_Decoration_Value'Val (Lines)));
         Take_Part (Decoration_Color_Part, Has (Decoration_Color_Part), Intern (Color));
         Take_Part (Decoration_Style_Part, Has (Decoration_Style_Part), Intern (Style));
         Take_Part (Decoration_Thickness_Part, Has (Decoration_Thickness_Part), Intern (Thickness));
      end Read_Text_Decoration;

      --  A box-sizing other than a widget's, in a widget stylesheet.
      --  The message is built on the heap: no frame holds text sized by
      --  the sheet.
      procedure Box_Sizing_Refused is
         Message : Unbounded_String;
      begin
         Invalid_Declarations := Invalid_Declarations + 1;
         Append (Message, "css: 'box-sizing: ");
         Append_Shown (Message, V);
         Append (Message, "' in '");
         Append_Shown (Message, Selector);
         Append (Message, "'; a widget's box is its border box, so a widget stylesheet"
                          & " takes border-box alone and drops the declaration");
         Report (To_String (Message));
      end Box_Sizing_Refused;

      --  A keyword whose value comes from outside the rule: `inherit`,
      --  and `unset` where the property inherits. The property is one
      --  the parser carries and the value is one it can hold none of,
      --  which is what Invalid_Declarations counts.
      procedure Wide_Refused is
      begin
         Invalid_Declarations := Invalid_Declarations + 1;
         Report
           ("css: '" & Shown (LV) & "' for '" & Shown (P) & "' in '" & Shown (Selector)
            & "'; Adi carries a value from a widget into its parts and"
            & " no further, so the declaration is dropped and what the"
            & " cascade already gave the property stands");
      end Wide_Refused;
   begin
      --  Decl_Table is the whole vocabulary, and tools/css_to_ada.py
      --  answers a name outside it with an unsupported-property
      --  diagnostic. This is the runtime saying the same. The length
      --  test is for a declaration that starts at its colon, where the
      --  name to report is empty.
      if Key = Decl_Unknown then
         if P'Length > 0 then
            Unsupported_Declarations := Unsupported_Declarations + 1;
            Report
              ("css: unsupported property '" & Shown (P) & "' in '" & Shown (Selector)
               & "'; the declaration is dropped");
         end if;
         return;
      end if;

      --  Floats, generated content, masks, a background image's
      --  geometry, table borders, caption sides, breaks inside words,
      --  stack levels, transforms and how a decoration is painted are the
      --  HTML view's, keywords and all.
      if Key in D_Float | D_Clear | D_Content | D_Mask_Image | D_Mask_Size | D_Mask_Position
              | D_Background_Position | D_Background_Repeat | D_Background_Size
              | D_Border_Collapse | D_Border_Spacing | D_Caption_Side | D_Z_Index
              | D_Overflow_Wrap | D_Word_Wrap | D_Word_Break | D_Transform | D_Translate
              | D_Text_Decoration_Color | D_Text_Decoration_Style | D_Text_Decoration_Thickness
        and then not Document_Sheet
      then
         Widget_Refused;
         return;
      end if;

      --  A widget's box is its border box. A widget sheet takes
      --  border-box as said and sets nothing; it refuses content-box and
      --  the keywords that come to it or to the parent's: `initial` and
      --  `unset`, content-box in CSS, and `inherit`, as it refuses
      --  `inherit` for every property but a colour. Any other value is
      --  invalid, `revert` among them, as everywhere.
      if Key = D_Box_Sizing and then not Document_Sheet then
         if LV = "border-box" then
            null;
         elsif LV in "content-box" | "initial" | "unset" | "inherit" then
            Box_Sizing_Refused;
         else
            Bad_Value;
         end if;
         return;
      end if;

      --  word-break is read for the one value that is another property's
      --  (CSS Text 3, 5.2), and is none of its own to clear or inherit.
      if Key = D_Word_Break then
         if LV = "break-word" then Take (Prop_Overflow_Wrap, Intern (Wrap_Anywhere));
         else
            Bad_Value;
         end if;
         return;
      end if;

      --  The CSS-wide keywords answer for every property, so they are
      --  read here rather than in each branch below. `initial` is the
      --  property taken to cleared, which Optional_Values resolves to
      --  the initial value and Merge keeps against a less specific
      --  rule; `unset` is that outside Inheritable_Properties, and
      --  `inherit` within it. `revert` is left to the grammars: Adi has
      --  one cascade origin, so it would be `initial` under another
      --  name, and claiming it would claim a cascade Adi has not got.
      --  A document's box-sizing holds `inherit` as a value, which the
      --  view resolves against the element's parent, as color's.
      if Key = D_Background and then Document_Sheet then
         Read_Background;
         return;
      elsif Key in D_Text_Decoration .. D_Text_Decoration_Thickness and then Document_Sheet then
         Read_Text_Decoration;
         return;
      end if;

      if LV = "initial" or else LV = "unset"
        or else (LV = "inherit" and then not Color_Reading (Key) and then Key /= D_Box_Sizing)
      then
         declare
            Target : constant Wide_Target := Wide_Target_Of (Key);
         begin
            if Takes_Parents (Key, Target, LV) then
               Declaration_Waits := True;
            elsif LV = "inherit"
              or else (LV = "unset" and then Inherits (Target))
            then
               Wide_Refused;
            else
               for I in 1 .. Target.Count loop
                  declare
                     Step : Wide_Step renames Target.Steps (I);
                  begin
                     if Step.Whole then
                        Clear_Property (Slots, Step.Prop);
                     else
                        Clear_Property (Slots, Step.Prop, Step.Part);
                     end if;
                  end;
               end loop;
            end if;
         end;
         return;
      end if;

      if Key = D_Color then
         if Parse_Color (V, CVal) then Take (Prop_Color, Intern (CVal)); else Bad_Value; end if;
      elsif Key in D_Background_Color | D_Background then
         if Parse_Color (V, CVal) then Take (Prop_Background_Color, Intern (CVal)); else Bad_Value; end if;
      elsif Key = D_Padding then
         if Parse_Box (V, Box) then Take (Prop_Padding, Intern (Box)); else Bad_Value; end if;
      elsif Key in D_Padding_Top | D_Padding_Block_Start then
         if Parse_Length (V, LVal) then
            Take (Prop_Padding, Edge_Part (Top), Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key in D_Padding_Right | D_Padding_Inline_End then
         if Parse_Length (V, LVal) then
            Take (Prop_Padding, Edge_Part (Right), Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key in D_Padding_Bottom | D_Padding_Block_End then
         if Parse_Length (V, LVal) then
            Take (Prop_Padding, Edge_Part (Bottom), Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key in D_Padding_Left | D_Padding_Inline_Start then
         if Parse_Length (V, LVal) then
            Take (Prop_Padding, Edge_Part (Left), Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Margin then
         declare
            Sides : Opt_Margin_Sides;
         begin
            if Parse_Margin_Shorthand (V, Sides) then
               --  The shorthand names all four sides, whichever count
               --  of values it was written with.
               for E in Edge loop
                  Take (Prop_Margin, Edge_Part (E), Intern (Sides (E).Value));
               end loop;
            else
               Bad_Value;
            end if;
         end;
      elsif Key in D_Margin_Block | D_Margin_Inline | D_Padding_Block | D_Padding_Inline then
         --  start [end], for left-to-right horizontal text.
         declare
            Tokens : Token_Vectors.Vector;
            Is_Margin : constant Boolean := Key in D_Margin_Block | D_Margin_Inline;
            First_Edge : constant Edge :=
              (if Key in D_Margin_Block | D_Padding_Block then Top else Left);
            Second_Edge : constant Edge :=
              (if Key in D_Margin_Block | D_Padding_Block then Bottom else Right);
            Read : Boolean;
            Values : array (1 .. 2) of Value_Ref := [others => No_Value_Ref];
         begin
            Split_Whitespace_Tokens (V, Tokens);
            Read := Natural (Tokens.Length) in 1 .. 2;
            if Read then
               for K in 1 .. Natural (Tokens.Length) loop
                  declare
                     Tok : constant String := To_String (Tokens (K));
                  begin
                     if Is_Margin and then Lower (Tok) = "auto" then
                        Values (K) := Intern (Auto_Margin);
                     elsif Parse_Length (Tok, LVal) then
                        Values (K) :=
                          (if Is_Margin then Intern (Margin (To_Length (LVal)))
                           else Intern (To_Length (LVal)));
                     else
                        Read := False;
                     end if;
                  end;
               end loop;
            end if;
            if Read then
               if Natural (Tokens.Length) = 1 then
                  Values (2) := Values (1);
               end if;
               Take ((if Is_Margin then Prop_Margin else Prop_Padding),
                     Edge_Part (First_Edge), Values (1));
               Take ((if Is_Margin then Prop_Margin else Prop_Padding),
                     Edge_Part (Second_Edge), Values (2));
            else
               Bad_Value;
            end if;
         end;
      elsif Key in D_Margin_Top | D_Margin_Block_Start then
         if Lower (V) = "auto" then
            Take (Prop_Margin, Edge_Part (Top), Intern (Auto_Margin));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Margin, Edge_Part (Top),
                  Intern (Margin (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key in D_Margin_Right | D_Margin_Inline_End then
         if Lower (V) = "auto" then
            Take (Prop_Margin, Edge_Part (Right), Intern (Auto_Margin));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Margin, Edge_Part (Right),
                  Intern (Margin (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key in D_Margin_Bottom | D_Margin_Block_End then
         if Lower (V) = "auto" then
            Take (Prop_Margin, Edge_Part (Bottom), Intern (Auto_Margin));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Margin, Edge_Part (Bottom),
                  Intern (Margin (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key in D_Margin_Left | D_Margin_Inline_Start then
         if Lower (V) = "auto" then
            Take (Prop_Margin, Edge_Part (Left), Intern (Auto_Margin));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Margin, Edge_Part (Left),
                  Intern (Margin (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Width then
         if Parse_Border_Width (V, BW) then Take (Prop_Border_Width, Intern (BW)); else Bad_Value; end if;
      elsif Key = D_Border_Top_Width then
         if Parse_Line_Width (V, LVal) then
            Take (Prop_Border_Width, Edge_Part (Top),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Right_Width then
         if Parse_Line_Width (V, LVal) then
            Take (Prop_Border_Width, Edge_Part (Right),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Bottom_Width then
         if Parse_Line_Width (V, LVal) then
            Take (Prop_Border_Width, Edge_Part (Bottom),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Left_Width then
         if Parse_Line_Width (V, LVal) then
            Take (Prop_Border_Width, Edge_Part (Left),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Color then
         if Parse_Color (V, CVal) then Take (Prop_Border_Color, Intern (Border_Color (CVal))); else Bad_Value; end if;
      elsif Key = D_Border_Top_Color then
         if Parse_Color (V, CVal) then
            Take (Prop_Border_Color, Edge_Part (Top), Intern (CVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Right_Color then
         if Parse_Color (V, CVal) then
            Take (Prop_Border_Color, Edge_Part (Right), Intern (CVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Bottom_Color then
         if Parse_Color (V, CVal) then
            Take (Prop_Border_Color, Edge_Part (Bottom), Intern (CVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Left_Color then
         if Parse_Color (V, CVal) then
            Take (Prop_Border_Color, Edge_Part (Left), Intern (CVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Style then
         if Parse_Border_Style_Value (V, Border_Side) then
            Take (Prop_Border_Style, Intern (Border_Style (Border_Side)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Top_Style then
         if Parse_Border_Style_Value (V, Border_Side) then
            Take (Prop_Border_Style, Edge_Part (Top), Intern (Border_Side));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Right_Style then
         if Parse_Border_Style_Value (V, Border_Side) then
            Take (Prop_Border_Style, Edge_Part (Right), Intern (Border_Side));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Bottom_Style then
         if Parse_Border_Style_Value (V, Border_Side) then
            Take (Prop_Border_Style, Edge_Part (Bottom), Intern (Border_Side));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Left_Style then
         if Parse_Border_Style_Value (V, Border_Side) then
            Take (Prop_Border_Style, Edge_Part (Left), Intern (Border_Side));
         else
            Bad_Value;
         end if;
      elsif Key in D_Border | D_Border_Top | D_Border_Right | D_Border_Bottom | D_Border_Left then
         --  A longhand the shorthand omits is reset to its initial value
         --  (CSS Backgrounds 3 4.4).
         Parse_Border_Shorthand_Components (
           V,
           Has_Border_Width,
           Border_Width_Val,
           Has_Border_Style,
           Border_Side,
           Has_Border_Color,
           Border_Color_Val,
           Border_All_Read);
         if not Border_All_Read
           or else not (Has_Border_Width or else Has_Border_Style
                        or else Has_Border_Color)
         then
            Bad_Value;
         elsif Key = D_Border then
            if Has_Border_Width then
               Take (Prop_Border_Width,
                     Intern (Border_Width (To_Length (Border_Width_Val))));
            else
               Clear_Property (Slots, Prop_Border_Width);
            end if;
            if Has_Border_Style then
               Take (Prop_Border_Style,
                     Intern (Border_Style (Border_Side)));
            else
               Clear_Property (Slots, Prop_Border_Style);
            end if;
            if Has_Border_Color then
               Take (Prop_Border_Color,
                     Intern (Border_Color (Border_Color_Val)));
            else
               Clear_Property (Slots, Prop_Border_Color);
            end if;
         else
            declare
               E : constant Edge :=
                 (case Key is
                     when D_Border_Top    => Top,
                     when D_Border_Right  => Right,
                     when D_Border_Bottom => Bottom,
                     when others          => Left);
            begin
               if Has_Border_Width then
                  Take (Prop_Border_Width, Edge_Part (E),
                        Intern (To_Length (Border_Width_Val)));
               else
                  Clear_Property (Slots, Prop_Border_Width, Edge_Part (E));
               end if;
               if Has_Border_Style then
                  Take (Prop_Border_Style, Edge_Part (E), Intern (Border_Side));
               else
                  Clear_Property (Slots, Prop_Border_Style, Edge_Part (E));
               end if;
               if Has_Border_Color then
                  Take (Prop_Border_Color, Edge_Part (E), Intern (Border_Color_Val));
               else
                  Clear_Property (Slots, Prop_Border_Color, Edge_Part (E));
               end if;
            end;
         end if;
      elsif Key = D_Border_Radius then
         if Parse_Border_Radius (V, BR) then Take (Prop_Border_Radius, Intern (BR)); else Bad_Value; end if;
      elsif Key = D_Border_Top_Left_Radius then
         if Parse_Length (V, LVal) then
            Take (Prop_Border_Radius, Corner_Part (Top_Left),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Top_Right_Radius then
         if Parse_Length (V, LVal) then
            Take (Prop_Border_Radius, Corner_Part (Top_Right),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Bottom_Right_Radius then
         if Parse_Length (V, LVal) then
            Take (Prop_Border_Radius, Corner_Part (Bottom_Right),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Bottom_Left_Radius then
         if Parse_Length (V, LVal) then
            Take (Prop_Border_Radius, Corner_Part (Bottom_Left),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Width then
         if Parse_Size_Value (V, SVal) then Take (Prop_Width, Intern (SVal)); else Bad_Value; end if;
      elsif Key = D_Height then
         if Parse_Size_Value (V, SVal) then Take (Prop_Height, Intern (SVal)); else Bad_Value; end if;
      elsif Key = D_Min_Width then
         if Parse_Size_Value (V, SVal, Minimum_Size) then
            Take (Prop_Min_Width, Intern (SVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Max_Width then
         if Parse_Size_Value (V, SVal, Maximum_Size) then
            Take (Prop_Max_Width, Intern (SVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Min_Height then
         if Parse_Size_Value (V, SVal, Minimum_Size) then
            Take (Prop_Min_Height, Intern (SVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Max_Height then
         if Parse_Size_Value (V, SVal, Maximum_Size) then
            Take (Prop_Max_Height, Intern (SVal));
         else
            Bad_Value;
         end if;
      elsif Key = D_Font_Family then
         if not Fits_In_Style (V) then
            null;  --  Fits_In_Style reports the length in its own words.
         elsif Is_Font_Family_List (V) then
            declare
               Family : constant Opt_Font.Optional := Set_Font_Family (V);
            begin
               if Opt_Font.Is_Set (Family) then
                  Take (Prop_Font_Family, Intern (Family.Value));
               end if;
            end;
         else
            Bad_Value;
         end if;
      elsif Key = D_Font_Size then
         declare
            Size : Length_Value;
         begin
            if Parse_Font_Size (V, Size) then Take (Prop_Font_Size, Intern (Size)); else Bad_Value; end if;
         end;
      elsif Key = D_Font_Weight then
         declare
            Weight : Font_Weight_Value;
         begin
            if Parse_Font_Weight (V, Weight) then
               Take (Prop_Font_Weight, Intern (Weight));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Font_Style then
         if LV = "normal" then Take (Prop_Font_Style, Intern (Style_Normal));
         elsif LV = "italic" then Take (Prop_Font_Style, Intern (Style_Italic));
         elsif LV = "oblique"
           or else (LV'Length > 8 and then LV (LV'First .. LV'First + 7) = "oblique "
                    and then Is_Oblique_Angle (LV (LV'First + 8 .. LV'Last)))
         then
            Take (Prop_Font_Style, Intern (Style_Oblique));
         else
            Bad_Value;
         end if;
      elsif Key = D_Font then
         Read_Font_Shorthand;
      elsif Key in D_Text_Decoration | D_Text_Decoration_Line then
         Read_Text_Decoration;
      elsif Key = D_List_Style_Type then
         if Parse_List_Style_Type_Value (V, List_Type_Val) then
            Take (Prop_List_Style_Type, Intern (List_Type_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_Background_Image then
         Read_Background_Longhand (Layer_Image);
      elsif Key = D_Background_Position then
         Read_Background_Longhand (Layer_Position);
      elsif Key = D_Background_Repeat then
         Read_Background_Longhand (Layer_Repeat);
      elsif Key = D_Background_Size then
         Read_Background_Longhand (Layer_Size);
      elsif Key = D_List_Style_Image then
         if LV = "none" then
            Take (Prop_List_Style_Image, Intern (No_List_Image));
         elsif Parse_URL_Function (V, URI_Text) then
            Take (Prop_List_Style_Image,
                  Intern (List_Image (To_String (URI_Text))));
         else
            Bad_Value;
         end if;
      elsif Key = D_List_Style_Position then
         if Parse_List_Style_Position_Value (V, List_Position_Val) then
            Take (Prop_List_Style_Position, Intern (List_Position_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_List_Style then
         if Parse_List_Style_Shorthand
           (V,
            List_Type_Val,
            List_Image_Val,
            List_Position_Val,
            List_Type_Set,
            List_Image_Set,
            List_Position_Set)
         then
            if List_Type_Set then
               Take (Prop_List_Style_Type, Intern (List_Type_Val));
            end if;
            if List_Image_Set then
               Take (Prop_List_Style_Image, Intern (List_Image_Val));
            end if;
            if List_Position_Set then
               Take (Prop_List_Style_Position,
                     Intern (List_Position_Val));
            end if;
         else
            Bad_Value;
         end if;
      elsif Key = D_White_Space then
         if LV = "normal" then Take (Prop_White_Space, Intern (WS_Normal));
         elsif LV = "nowrap" then Take (Prop_White_Space, Intern (WS_Nowrap));
         elsif LV = "pre" then Take (Prop_White_Space, Intern (WS_Pre));
         elsif LV = "pre-wrap" then Take (Prop_White_Space, Intern (WS_Pre_Wrap));
         elsif LV = "pre-line" then Take (Prop_White_Space, Intern (WS_Pre_Line));
         else
            Bad_Value;
         end if;
      elsif Key = D_Direction then
         if LV = "ltr" then Take (Prop_Direction, Intern (Dir_LTR));
         elsif LV = "rtl" then Take (Prop_Direction, Intern (Dir_RTL));
         else
            Bad_Value;
         end if;
      elsif Key = D_Unicode_Bidi then
         if LV = "normal" then Take (Prop_Unicode_Bidi, Intern (Bidi_Normal));
         elsif LV = "embed" then Take (Prop_Unicode_Bidi, Intern (Bidi_Embed));
         elsif LV = "isolate" then Take (Prop_Unicode_Bidi, Intern (Bidi_Isolate));
         elsif LV = "bidi-override" then
            Take (Prop_Unicode_Bidi, Intern (Bidi_Override));
         elsif LV = "isolate-override" then
            Take (Prop_Unicode_Bidi, Intern (Bidi_Isolate_Override));
         elsif LV = "plaintext" then
            Take (Prop_Unicode_Bidi, Intern (Bidi_Plaintext));
         else
            Bad_Value;
         end if;
      elsif Key = D_Text_Overflow then
         if LV = "clip" then Take (Prop_Text_Overflow, Intern (Text_Overflow_Value'(Overflow_Clip)));
         elsif LV = "ellipsis" then Take (Prop_Text_Overflow, Intern (Overflow_Ellipsis));
         else
            Bad_Value;
         end if;
      elsif Key = D_Line_Height then
         declare
            LH : Line_Height_Value;
         begin
            if Parse_Line_Height (V, LH) then
               Take (Prop_Line_Height, Intern (LH));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Text_Align then
         if LV = "left" then Take (Prop_Text_Align, Intern (Text_Left));
         elsif LV = "right" then Take (Prop_Text_Align, Intern (Text_Right));
         elsif LV = "center" then Take (Prop_Text_Align, Intern (Text_Center));
         elsif LV = "justify" then Take (Prop_Text_Align, Intern (Text_Justify));
         elsif LV = "start" then Take (Prop_Text_Align, Intern (Text_Start));
         elsif LV = "end" then Take (Prop_Text_Align, Intern (Text_End));
         else
            Bad_Value;
         end if;
      elsif Key = D_Text_Wrap_Mode then
         if LV = "wrap" then Take (Prop_Text_Wrap_Mode, Intern (TWM_Wrap));
         elsif LV = "nowrap" then Take (Prop_Text_Wrap_Mode, Intern (TWM_Nowrap));
         else
            Bad_Value;
         end if;
      elsif Key = D_Vertical_Align then
         if LV = "baseline" then Take (Prop_Vertical_Align, Intern (VA_Baseline));
         elsif LV = "top" then Take (Prop_Vertical_Align, Intern (VA_Top));
         elsif LV = "middle" then Take (Prop_Vertical_Align, Intern (VA_Middle));
         elsif LV = "bottom" then Take (Prop_Vertical_Align, Intern (VA_Bottom));
         elsif LV = "text-top" then Take (Prop_Vertical_Align, Intern (VA_Text_Top));
         elsif LV = "text-bottom" then Take (Prop_Vertical_Align, Intern (VA_Text_Bottom));
         elsif LV = "sub" then Take (Prop_Vertical_Align, Intern (VA_Sub));
         elsif LV = "super" then Take (Prop_Vertical_Align, Intern (VA_Super));
         else
            Bad_Value;
         end if;
      elsif Key = D_Display then
         if LV = "none" then Take (Prop_Display, Intern (Display_Value'(Display_None)));
         elsif LV = "block" then Take (Prop_Display, Intern (Display_Value'(Block)));
         elsif LV = "inline" then Take (Prop_Display, Intern (Display_Value'(Inline)));
         elsif LV = "inline-block" then Take (Prop_Display, Intern (Display_Value'(Inline_Block)));
         elsif LV = "flex" then Take (Prop_Display, Intern (Display_Value'(Flex)));
         elsif LV = "inline-flex" then Take (Prop_Display, Intern (Display_Value'(Inline_Flex)));
         elsif LV = "grid" then Take (Prop_Display, Intern (Display_Value'(Grid)));
         elsif LV = "inline-grid" then Take (Prop_Display, Intern (Display_Value'(Inline_Grid)));
         elsif LV in "flow-root" | "table" | "inline-table" | "table-caption" | "contents" then
            if Document_Sheet then
               Take (Prop_Display,
                     Intern (Display_Value'(if LV = "table" then Table
                                            elsif LV = "flow-root" then Flow_Root
                                            elsif LV = "inline-table" then Inline_Table
                                            elsif LV = "contents" then Display_Contents
                                            else Table_Caption)));
            else
               Widget_Refused;
            end if;
         else
            Bad_Value;
         end if;
      elsif Key = D_Position then
         if LV = "static" then Take (Prop_Position, Intern (Position_Value'(Static)));
         elsif LV = "relative" then Take (Prop_Position, Intern (Position_Value'(Relative)));
         elsif LV = "absolute" then Take (Prop_Position, Intern (Position_Value'(Absolute)));
         elsif LV = "fixed" then Take (Prop_Position, Intern (Position_Value'(Fixed)));
         elsif LV = "sticky" then Take (Prop_Position, Intern (Position_Value'(Sticky)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Top then
         if LV = "auto" then
            Take (Prop_Top, Intern (Auto_Inset));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Top, Intern (Inset (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key = D_Right then
         if LV = "auto" then
            Take (Prop_Right, Intern (Auto_Inset));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Right, Intern (Inset (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key = D_Bottom then
         if LV = "auto" then
            Take (Prop_Bottom, Intern (Auto_Inset));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Bottom, Intern (Inset (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key = D_Left then
         if LV = "auto" then
            Take (Prop_Left, Intern (Auto_Inset));
         elsif Parse_Length (V, LVal) then
            Take (Prop_Left, Intern (Inset (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      --  One to four values, top, right, bottom, left, as margin takes
      --  them (CSS Position 3, 3.1).
      elsif Key = D_Inset then
         declare
            Tokens : Token_Vectors.Vector;
            Sides  : array (1 .. 4) of Inset_Value := [others => Auto_Inset];
            Read   : Boolean;
         begin
            Split_Whitespace_Tokens (V, Tokens);
            Read := Natural (Tokens.Length) in 1 .. 4;
            if Read then
               for K in 1 .. Natural (Tokens.Length) loop
                  declare
                     Tok : constant String := To_String (Tokens (K));
                  begin
                     if Lower (Tok) = "auto" then
                        Sides (K) := Auto_Inset;
                     elsif Parse_Length (Tok, LVal) then
                        Sides (K) := Inset (To_Length (LVal));
                     else
                        Read := False;
                     end if;
                  end;
               end loop;
            end if;
            if Read then
               case Natural (Tokens.Length) is
                  when 1 => Sides (2 .. 4) := [others => Sides (1)];
                  when 2 => Sides (3) := Sides (1); Sides (4) := Sides (2);
                  when 3 => Sides (4) := Sides (2);
                  when others => null;
               end case;
               Take (Prop_Top, Intern (Sides (1)));
               Take (Prop_Right, Intern (Sides (2)));
               Take (Prop_Bottom, Intern (Sides (3)));
               Take (Prop_Left, Intern (Sides (4)));
            else
               Bad_Value;
            end if;
         end;
      --  One value is both axes; two are overflow-x, then overflow-y
      --  (CSS Overflow 3, 3.1).
      elsif Key = D_Overflow then
         declare
            Tokens : Token_Vectors.Vector;
            Y_Val  : Overflow_Value;
         begin
            Split_Whitespace_Tokens (LV, Tokens);
            if Natural (Tokens.Length) = 1
              and then Parse_Overflow_Value (To_String (Tokens (1)), Overflow_Val)
            then
               Take (Prop_Overflow, Intern (Overflow_Val));
            elsif Natural (Tokens.Length) = 2
              and then Parse_Overflow_Value (To_String (Tokens (1)), Overflow_Val)
              and then Parse_Overflow_Value (To_String (Tokens (2)), Y_Val)
            then
               Take (Prop_Overflow_X, Intern (Overflow_Val));
               Take (Prop_Overflow_Y, Intern (Y_Val));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Overflow_X then
         if Parse_Overflow_Value (LV, Overflow_Val) then
            Take (Prop_Overflow_X, Intern (Overflow_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_Overflow_Y then
         if Parse_Overflow_Value (LV, Overflow_Val) then
            Take (Prop_Overflow_Y, Intern (Overflow_Val));
         else
            Bad_Value;
         end if;
      --  Opacity's grammar is <number> with no range in it, so CSS Color
      --  4 is free to say an out-of-range value "is not invalid" and is
      --  clamped instead. It clamps at computed-value time and keeps the
      --  number as specified; Opacity_Value cannot hold one, so this
      --  clamps on the way in. Same computed result, and it only shows
      --  where the specified value is read back rather than used.
      elsif Key = D_Opacity then
         if Number_Value (V, F) then
            Take (Prop_Opacity,
                  Intern (Opacity_Value
                            (Float'Max (0.0, Float'Min (1.0, F)))));
         else
            Bad_Value;
         end if;
      --  SVG painting (SVG 2 §13.4, §13.5).
      elsif Key in D_Fill | D_Stroke then
         declare
            Paint_Val : Paint_Id;
         begin
            if Parse_Paint (V, Paint_Val) then
               Take ((if Key = D_Fill then Prop_Fill else Prop_Stroke),
                     Intern (Paint_Val));
            else
               Bad_Value;
            end if;
         end;
      elsif Key in D_Fill_Opacity | D_Stroke_Opacity then
         declare
            Alpha : Opacity_Value;
         begin
            if Parse_Alpha (V, Alpha) then
               Take ((if Key = D_Fill_Opacity then Prop_Fill_Opacity
                      else Prop_Stroke_Opacity),
                     Intern (Alpha));
            else
               Bad_Value;
            end if;
         end;
      elsif Key in D_Stroke_Width | D_Stroke_Dashoffset then
         declare
            Len : Length_Value;
         begin
            --  A negative stroke-width is invalid (§13.5.3); an offset
            --  may be negative.
            if Parse_SVG_Length (V, Len, Non_Negative => Key = D_Stroke_Width) then
               Take ((if Key = D_Stroke_Width then Prop_Stroke_Width
                      else Prop_Stroke_Dashoffset),
                     Intern (Len));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Stroke_Dasharray then
         declare
            Dash_Val : Dash_Array_Id;
         begin
            if Parse_Dash_Array (V, Dash_Val) then
               Take (Prop_Stroke_Dasharray, Intern (Dash_Val));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Stroke_Miterlimit then
         --  CSS Fill and Stroke 3 §4.2.5: below one is invalid.
         if Number_Value (V, F, Least => 1.0) then
            Take (Prop_Stroke_Miterlimit, Intern (Miter_Limit_Value (F)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Z_Index then
         declare
            Level : Integer;
         begin
            if LV = "auto" then
               Take (Prop_Z_Index, Intern (Auto_Z_Index));
            elsif CSS_Integer (V, Level) or else Integer_Calc (V, Level) then
               Take (Prop_Z_Index, Intern (Z_Level (Level)));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Border_Collapse then
         if LV = "separate" then Take (Prop_Border_Collapse, Intern (Separate_Borders));
         elsif LV = "collapse" then Take (Prop_Border_Collapse, Intern (Collapse_Borders));
         else
            Bad_Value;
         end if;
      elsif Key in D_Overflow_Wrap | D_Word_Wrap then
         if LV = "normal" then Take (Prop_Overflow_Wrap, Intern (Wrap_Normal));
         elsif LV = "break-word" then Take (Prop_Overflow_Wrap, Intern (Wrap_Break_Word));
         elsif LV = "anywhere" then Take (Prop_Overflow_Wrap, Intern (Wrap_Anywhere));
         else
            Bad_Value;
         end if;
      elsif Key = D_Caption_Side then
         if LV = "top" then Take (Prop_Caption_Side, Intern (Caption_Top));
         elsif LV = "bottom" then Take (Prop_Caption_Side, Intern (Caption_Bottom));
         else
            Bad_Value;
         end if;
      elsif Key = D_Border_Spacing then
         declare
            Spacing : Dash_Array_Id;
         begin
            if Parse_Spacing (V, Spacing) then
               Take (Prop_Border_Spacing, Intern (Spacing));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Box_Sizing then
         if LV = "content-box" then Take (Prop_Box_Sizing, Intern (Content_Box_Sizing));
         elsif LV = "border-box" then Take (Prop_Box_Sizing, Intern (Border_Box_Sizing));
         elsif LV = "inherit" then Take (Prop_Box_Sizing, Intern (Inherit_Box_Sizing));
         else
            Bad_Value;
         end if;
      elsif Key = D_Fill_Rule then
         if LV = "nonzero" then Take (Prop_Fill_Rule, Intern (Fill_Nonzero));
         elsif LV = "evenodd" then Take (Prop_Fill_Rule, Intern (Fill_Evenodd));
         else
            Bad_Value;
         end if;
      elsif Key = D_Stroke_Linecap then
         if LV = "butt" then Take (Prop_Stroke_Linecap, Intern (Cap_Butt));
         elsif LV = "round" then Take (Prop_Stroke_Linecap, Intern (Cap_Round));
         elsif LV = "square" then Take (Prop_Stroke_Linecap, Intern (Cap_Square));
         else
            Bad_Value;
         end if;
      elsif Key = D_Stroke_Linejoin then
         if LV = "miter" then Take (Prop_Stroke_Linejoin, Intern (Join_Miter));
         elsif LV = "round" then Take (Prop_Stroke_Linejoin, Intern (Join_Round));
         elsif LV = "bevel" then Take (Prop_Stroke_Linejoin, Intern (Join_Bevel));
         else
            Bad_Value;
         end if;
      elsif Key = D_Cursor then
         if LV = "auto" then Take (Prop_Cursor, Intern (Cursor_Auto));
         elsif LV = "default" then Take (Prop_Cursor, Intern (Cursor_Default));
         elsif LV = "pointer" then Take (Prop_Cursor, Intern (Cursor_Pointer));
         elsif LV = "text" then Take (Prop_Cursor, Intern (Cursor_Text));
         elsif LV = "move" then Take (Prop_Cursor, Intern (Cursor_Move));
         elsif LV = "not-allowed" then Take (Prop_Cursor, Intern (Cursor_Not_Allowed));
         elsif LV = "wait" then Take (Prop_Cursor, Intern (Cursor_Wait));
         elsif LV = "crosshair" then Take (Prop_Cursor, Intern (Cursor_Crosshair));
         elsif LV = "grab" then Take (Prop_Cursor, Intern (Cursor_Grab));
         elsif LV = "grabbing" then Take (Prop_Cursor, Intern (Cursor_Grabbing));
         else
            Bad_Value;
         end if;
      elsif Key = D_Float then
         if LV = "none" then Take (Prop_Float, Intern (Float_None));
         elsif LV = "left" or else LV = "inline-start" then Take (Prop_Float, Intern (Float_Left));
         elsif LV = "right" or else LV = "inline-end" then Take (Prop_Float, Intern (Float_Right));
         else
            Bad_Value;
         end if;
      elsif Key = D_Content then
         declare
            C : Content_Value;
         begin
            if Parse_Content_Value (V, C) then
               Take (Prop_Content, Intern (C));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Clear then
         if LV = "none" then Take (Prop_Clear, Intern (Clear_None));
         elsif LV = "left" or else LV = "inline-start" then Take (Prop_Clear, Intern (Clear_Left));
         elsif LV = "right" or else LV = "inline-end" then Take (Prop_Clear, Intern (Clear_Right));
         elsif LV = "both" then Take (Prop_Clear, Intern (Clear_Both));
         else
            Bad_Value;
         end if;
      elsif Key = D_Visibility then
         if LV = "visible" then Take (Prop_Visibility, Intern (Visibility_Visible));
         elsif LV = "hidden" then Take (Prop_Visibility, Intern (Visibility_Hidden));
         elsif LV = "collapse" then Take (Prop_Visibility, Intern (Visibility_Collapse));
         else
            Bad_Value;
         end if;
      elsif Key = D_Object_Fit then
         if LV = "fill" then Take (Prop_Object_Fit, Intern (Fit_Fill));
         elsif LV = "contain" then Take (Prop_Object_Fit, Intern (Fit_Contain));
         elsif LV = "cover" then Take (Prop_Object_Fit, Intern (Fit_Cover));
         elsif LV = "none" then Take (Prop_Object_Fit, Intern (Fit_None));
         elsif LV = "scale-down" then Take (Prop_Object_Fit, Intern (Fit_Scale_Down));
         else
            Bad_Value;
         end if;
      elsif Key = D_Object_Position then
         if Parse_Object_Position_Value (V, Object_Pos_Val) then
            Take (Prop_Object_Position, Intern (Object_Pos_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_Mask_Image then
         if LV = "none" then
            Take (Prop_Mask_Image, Intern (No_Background_Image));
         elsif Parse_URL_Function (V, URI_Text) then
            Take (Prop_Mask_Image, Intern (Background_Image_URL (To_String (URI_Text))));
         else
            Bad_Value;
         end if;
      elsif Key in D_Transform | D_Translate then
         declare
            Part  : constant Slot_Part :=
              (if Key = D_Transform then First_Part else Translate_Part);
            Parts : Token_Vectors.Vector;
         begin
            Split_Whitespace_Tokens (V, Parts);
            if LV = "none" then
               Clear_Property (Slots, Prop_Transform, Part);
            elsif (if Key = D_Transform then Parse_Transform (V, Object_Pos_Val)
                   else Parse_Move (Parts, Object_Pos_Val))
            then
               Apply_Property (Slots, Prop_Transform, Part, Intern (Object_Pos_Val));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Mask_Position then
         if Parse_Layer_Position (V, Object_Pos_Val) then
            Take (Prop_Mask_Position, Intern (Object_Pos_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_Mask_Size then
         declare
            Size : Mask_Size_Value;
         begin
            if Parse_Layer_Size (V, Size) then
               Take (Prop_Mask_Size, Intern (Size));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Flex_Direction then
         declare
            D : Flex_Direction_Value;
         begin
            if Parse_Flex_Direction (LV, D) then Take (Prop_Flex_Direction, Intern (D)); else Bad_Value; end if;
         end;
      elsif Key = D_Flex_Wrap then
         declare
            W : Flex_Wrap_Value;
         begin
            if Parse_Flex_Wrap (LV, W) then Take (Prop_Flex_Wrap, Intern (W)); else Bad_Value; end if;
         end;
      elsif Key = D_Flex_Flow then
         --  Either or both, in either order; the one left out is
         --  initial (CSS Flexbox 5.3).
         declare
            Tokens : Token_Vectors.Vector;
            D      : Flex_Direction_Value := Default_Flex_Direction;
            W      : Flex_Wrap_Value := Default_Flex_Wrap;
            Has_D, Has_W : Boolean := False;
            Read   : Boolean := True;
         begin
            Split_Whitespace_Tokens (LV, Tokens);
            for T of Tokens loop
               if not Has_D and then Parse_Flex_Direction (To_String (T), D) then
                  Has_D := True;
               elsif not Has_W and then Parse_Flex_Wrap (To_String (T), W) then
                  Has_W := True;
               else
                  Read := False;
               end if;
            end loop;
            if Read and then (Has_D or else Has_W) then
               Take (Prop_Flex_Direction, Intern (D));
               Take (Prop_Flex_Wrap, Intern (W));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Justify_Content then
         declare
            J : Justify_Content_Value;
         begin
            if Parse_Justify_Content (One_Spaced (LV), J) then Take (Prop_Justify_Content, Intern (J)); else Bad_Value; end if;
         end;
      elsif Key = D_Align_Items then
         declare
            A : Align_Items_Value;
         begin
            if Parse_Align_Items (One_Spaced (LV), A) then Take (Prop_Align_Items, Intern (A)); else Bad_Value; end if;
         end;
      elsif Key = D_Align_Self then
         declare
            A : Align_Self_Value;
         begin
            if Parse_Align_Self (One_Spaced (LV), A) then Take (Prop_Align_Self, Intern (A)); else Bad_Value; end if;
         end;
      elsif Key = D_Align_Content then
         declare
            A : Align_Content_Value;
         begin
            if Parse_Align_Content (One_Spaced (LV), A) then Take (Prop_Align_Content, Intern (A)); else Bad_Value; end if;
         end;
      elsif Key in D_Justify_Items | D_Justify_Self then
         declare
            J : Justify_Value;
         begin
            if Parse_Justify (One_Spaced (LV), Key = D_Justify_Items, J) then
               Take ((if Key = D_Justify_Items then Prop_Justify_Items else Prop_Justify_Self),
                     Intern (J));
            else
               Bad_Value;
            end if;
         end;
      elsif Key in D_Place_Content | D_Place_Items | D_Place_Self then
         --  The align longhand, then the justify one, which takes the
         --  first value when the second is left out (CSS Box Alignment
         --  3 5.3, 6.4, 6.5). Either may be words ("safe center"): the
         --  first split of the words both halves read is taken.
         declare
            W     : constant String := One_Spaced (LV);
            Taken : Boolean := False;

            function Both (First, Second : String) return Boolean is
               JC : Justify_Content_Value;
               AC : Align_Content_Value;
               AI : Align_Items_Value;
               AS : Align_Self_Value;
               J  : Justify_Value;
            begin
               if Key = D_Place_Content then
                  if Parse_Align_Content (First, AC) and then Parse_Justify_Content (Second, JC) then
                     Take (Prop_Align_Content, Intern (AC));
                     Take (Prop_Justify_Content, Intern (JC));
                     return True;
                  end if;
               elsif Key = D_Place_Items then
                  if Parse_Align_Items (First, AI) and then Parse_Justify (Second, True, J)
                    and then J not in Justify_Legacy .. Justify_Legacy_Center
                  then
                     Take (Prop_Align_Items, Intern (AI));
                     Take (Prop_Justify_Items, Intern (J));
                     return True;
                  end if;
               elsif Parse_Align_Self (First, AS) and then Parse_Justify (Second, False, J) then
                  Take (Prop_Align_Self, Intern (AS));
                  Take (Prop_Justify_Self, Intern (J));
                  return True;
               end if;
               return False;
            end Both;
         begin
            for K in W'Range loop
               if W (K) = ' ' and then Both (W (W'First .. K - 1), W (K + 1 .. W'Last)) then
                  Taken := True;
                  exit;
               end if;
            end loop;
            if not Taken and then not (W'Length > 0 and then Both (W, W)) then
               Bad_Value;
            end if;
         end;
      elsif Key = D_Gap or else Key = D_Grid_Gap then
         if Parse_Length_List (V, Ls) then
            if Ls.Length = 1 then
               Take (Prop_Gap, Intern (Gap (To_Length (Ls (1)))));
            elsif Ls.Length >= 2 then
               Take (Prop_Gap,
                     Intern (Gap (To_Length (Ls (1)), To_Length (Ls (2)))));
            end if;
         else
            Bad_Value;
         end if;
      elsif Key in D_Row_Gap | D_Column_Gap | D_Grid_Row_Gap | D_Grid_Column_Gap then
         if Parse_Length (V, LVal) then
            --  An axis is a slot of its own, so a longhand leaves the
            --  other axis as it was -- unnamed here, or whatever a
            --  preceding shorthand in this rule set left.
            Take (Prop_Gap,
                  (if Key in D_Row_Gap | D_Grid_Row_Gap then Gap_Row_Part
                   else Gap_Column_Part),
                  Intern (To_Length (LVal)));
         else
            Bad_Value;
         end if;
      --  The flex factors carry their range in the grammar itself,
      --  <number [0,inf]>, and CSS Values 4 makes a value outside a
      --  bracketed range invalid rather than clamped. So a negative one
      --  is dropped, where an out-of-range opacity above is not.
      elsif Key = D_Flex_Grow then
         if Number_Value (V, F, Least => 0.0) then
            Take (Prop_Flex_Grow, Intern (Flex_Grow_Value (F)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Flex_Shrink then
         if Number_Value (V, F, Least => 0.0) then
            Take (Prop_Flex_Shrink, Intern (Flex_Shrink_Value (F)));
         else
            Bad_Value;
         end if;
      elsif Key = D_Flex then
         --  none, auto, or grow [shrink] and a basis in either order. An
         --  omitted shrink is 1; an omitted basis is 0 after a grow, and a
         --  basis alone grows and shrinks by 1.
         declare
            Tokens  : Token_Vectors.Vector;
            Grow    : Float := 1.0;
            Shrink  : Float := 1.0;
            Basis_V : Flex_Basis_Value := Auto_Basis;
            Numbers : Natural := 0;
            Has_Basis : Boolean := False;
            Read    : Boolean := True;
            Num     : Float;
            Last_Was_Number : Boolean := False;
         begin
            if LV = "none" then
               Grow := 0.0;
               Shrink := 0.0;
               Has_Basis := True;
            elsif LV = "auto" then
               Has_Basis := True;
            else
               Split_Whitespace_Tokens (V, Tokens);
               if Natural (Tokens.Length) not in 1 .. 3 then
                  Read := False;
               end if;
               for T of Tokens loop
                  declare
                     Tok : constant String := To_String (T);
                     Low : constant String := Lower (Tok);
                     After_Number : constant Boolean := Last_Was_Number;
                  begin
                     Last_Was_Number := False;
                     --  A bare number is the grow factor, or the shrink
                     --  factor right after it; any other is the basis.
                     if (Numbers = 0 or else (Numbers = 1 and then After_Number))
                       and then Number_Value (Tok, Num, Least => 0.0)
                     then
                        if Numbers = 0 then
                           Grow := Num;
                        else
                           Shrink := Num;
                        end if;
                        Numbers := Numbers + 1;
                        Last_Was_Number := True;
                     elsif not Has_Basis and then Low = "auto" then
                        Basis_V := Auto_Basis;
                        Has_Basis := True;
                     elsif not Has_Basis and then Low = "content" then
                        Basis_V := Content_Basis;
                        Has_Basis := True;
                     elsif not Has_Basis and then Parse_Length (Tok, LVal) then
                        Basis_V := Basis (To_Length (LVal));
                        Has_Basis := True;
                     else
                        Read := False;
                     end if;
                  end;
               end loop;
               if Numbers > 0 and then not Has_Basis then
                  Basis_V := Basis (Px (0.0));
                  Has_Basis := True;
               end if;
            end if;
            if Read and then Has_Basis then
               Take (Prop_Flex_Grow, Intern (Flex_Grow_Value (Grow)));
               Take (Prop_Flex_Shrink, Intern (Flex_Shrink_Value (Shrink)));
               Take (Prop_Flex_Basis, Intern (Basis_V));
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Flex_Basis then
         if LV = "auto" then Take (Prop_Flex_Basis, Intern (Auto_Basis));
         elsif LV = "content" then Take (Prop_Flex_Basis, Intern (Content_Basis));
         elsif Parse_Length (V, LVal) then Take (Prop_Flex_Basis, Intern (Basis (To_Length (LVal))));
         else
            Bad_Value;
         end if;
      elsif Key = D_Order then
         if Parse_Integer (V, I) or else Integer_Calc (V, I) then Take (Prop_Order, Intern (Order_Value (I))); else Bad_Value; end if;
      elsif Key in D_Grid | D_Grid_Template | D_Grid_Template_Columns | D_Grid_Template_Rows
                 | D_Grid_Auto_Columns | D_Grid_Auto_Rows
      then
         Read_Grid_Tracks;
      elsif Key = D_Grid_Auto_Flow then
         declare
            F : Grid_Auto_Flow_Value;
         begin
            if Parse_Auto_Flow (One_Spaced (LV), F) then Take (Prop_Grid_Auto_Flow, Intern (F)); else Bad_Value; end if;
         end;
      elsif Key = D_Grid_Template_Areas then
         if LV = "none" then
            Take (Prop_Grid_Template_Areas, Intern (No_Grid_Areas));
         else
            declare
               Normal : constant String := Adi.Grid_Areas.Normal_Form (V);
               Areas  : constant Opt_Grid_Areas.Optional :=
                 (if Normal = "" then Opt_Grid_Areas.Unset else Set_Grid_Areas (Normal));
            begin
               if Opt_Grid_Areas.Is_Set (Areas) then
                  Take (Prop_Grid_Template_Areas, Intern (Areas.Value));
               else
                  Bad_Value;
               end if;
            end;
         end if;
      elsif Key = D_Grid_Area then
         --  The four lines, and the numeric fields where they hold the
         --  value: a number, a span, an area's name as auto.
         if not Take_Lines ([others => True]) then
            Bad_Value;
         else
            declare
               --  A line: a positive number, "span N", or auto (0).
               function Line (Text : String; Number : out Natural; Span : out Boolean)
                 return Boolean
               is
                  T : constant String := Lower (Trimmed (Text));
                  I : Integer;
               begin
                  Number := 0;
                  Span := False;
                  if T = "auto" then
                     return True;
                  elsif T'Length > 5 and then T (T'First .. T'First + 3) = "span"
                    and then Is_Whitespace (T (T'First + 4))
                  then
                     Span := True;
                     return Parse_Natural (Trimmed (T (T'First + 5 .. T'Last)), Number)
                       and then Number > 0;
                  end if;
                  if Parse_Integer (T, I) and then I > 0 then
                     Number := Natural (I);
                     return True;
                  end if;
                  return False;
               end Line;

               function Is_Name (T : String) return Boolean is
                 (T'Length > 0
                  and then T (T'First) not in '0' .. '9' | '-'
                  and then (for all C of T =>
                              C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-'
                              or else Character'Pos (C) >= 128));

               Parts : array (1 .. 4) of Natural := [others => 0];
               Spans : array (1 .. 4) of Boolean := [others => False];
               Count : Natural := 0;
               Start : Positive := V'First;
               Read  : Boolean := True;
               Name  : constant String := Trimmed (V);
            begin
               if Is_Name (Name) and then Lower (Name) /= "auto" then
                  Take (Prop_Grid_Row, Intern (Grid_Row_Value (0)));
                  Take (Prop_Grid_Column, Intern (Grid_Column_Value (0)));
                  Take (Prop_Grid_Row_Span, Intern (Grid_Row_Span_Value (1)));
                  Take (Prop_Grid_Column_Span, Intern (Grid_Column_Span_Value (1)));
               else
                  --  row-start / column-start / row-end / column-end
                  for K in V'First .. V'Last + 1 loop
                     if K > V'Last or else V (K) = '/' then
                        Count := Count + 1;
                        if Count = 4 and then Trimmed (V (Start .. K - 1)) = "-1" then
                           --  The column end at the last line.
                           Parts (4) := Natural (Grid_Span_To_End);
                           Spans (4) := True;
                        elsif Count > 4
                          or else not Line (V (Start .. K - 1), Parts (Count), Spans (Count))
                          or else (Count <= 2 and then Spans (Count))
                        then
                           Read := False;
                           exit;
                        end if;
                        Start := K + 1;
                     end if;
                  end loop;
                  if Read then
                     declare
                        function Span_Of (Start_Line : Natural; End_Part : Positive) return Positive is
                          (if End_Part > Count or else Parts (End_Part) = 0 then 1
                           elsif Spans (End_Part) then Parts (End_Part)
                           elsif Start_Line > 0 and then Parts (End_Part) > Start_Line
                           then Parts (End_Part) - Start_Line
                           else 1);
                     begin
                        Take (Prop_Grid_Row, Intern (Grid_Row_Value (Parts (1))));
                        Take (Prop_Grid_Column, Intern (Grid_Column_Value (Parts (2))));
                        Take (Prop_Grid_Row_Span,
                              Intern (Grid_Row_Span_Value (Span_Of (Parts (1), 3))));
                        Take (Prop_Grid_Column_Span,
                              Intern (Grid_Column_Span_Value (Span_Of (Parts (2), 4))));
                     end;
                  end if;
               end if;
            end;
         end if;
      elsif Key in D_Grid_Column_Start | D_Grid_Row_Start then
         if not Take_Lines
                  (if Key = D_Grid_Column_Start
                   then [Column_Start_Line => True, others => False]
                   else [Row_Start_Line => True, others => False])
         then
            Bad_Value;
         else
            --  The numeric field as well: a line, or auto. A span here is
            --  the start's, which the field cannot hold.
            declare
               Is_Col : constant Boolean := Key = D_Grid_Column_Start;
               N      : Integer;
            begin
               if LV = "auto" then
                  if Is_Col then
                     Take (Prop_Grid_Column, Intern (Grid_Column_Value (0)));
                  else
                     Take (Prop_Grid_Row, Intern (Grid_Row_Value (0)));
                  end if;
               elsif Parse_Integer (V, N) and then N > 0 then
                  if Is_Col then
                     Take (Prop_Grid_Column, Intern (Grid_Column_Value (N)));
                  else
                     Take (Prop_Grid_Row, Intern (Grid_Row_Value (N)));
                  end if;
               end if;
            end;
         end if;
      elsif Key in D_Grid_Column_End | D_Grid_Row_End then
         if not Take_Lines
                  (if Key = D_Grid_Column_End
                   then [Column_End_Line => True, others => False]
                   else [Row_End_Line => True, others => False])
         then
            Bad_Value;
         else
            --  The numeric fields as well: span N, auto, or for a column
            --  -1, the last line. Any other line needs the start to make a
            --  span of, and is left to the line.
            declare
               Is_Col : constant Boolean := Key = D_Grid_Column_End;
               N      : Integer;
            begin
               if LV = "auto" then
                  if Is_Col then
                     Take (Prop_Grid_Column_Span, Intern (Grid_Column_Span_Value (1)));
                  else
                     Take (Prop_Grid_Row_Span, Intern (Grid_Row_Span_Value (1)));
                  end if;
               elsif Grid_Span_Of (LV, N) then
                  if Is_Col then
                     Take (Prop_Grid_Column_Span, Intern (Grid_Column_Span_Value (N)));
                  else
                     Take (Prop_Grid_Row_Span, Intern (Grid_Row_Span_Value (N)));
                  end if;
               elsif Is_Col and then Parse_Integer (V, N) and then N = -1 then
                  Take (Prop_Grid_Column_Span,
                        Intern (Grid_Span_To_End));
               end if;
            end;
         end if;
      elsif Key = D_Grid_Column or else Key = D_Grid_Row then
         if not Take_Lines
                  (if Key = D_Grid_Column
                   then [Column_Start_Line | Column_End_Line => True, others => False]
                   else [Row_Start_Line | Row_End_Line => True, others => False])
         then
            Bad_Value;
         else
            --  The numeric fields as well, where they hold the value.
            declare
               Slash_Pos   : Natural := 0;
               Start_Val   : Integer;
               Span_Val    : Natural;
               Is_Col      : constant Boolean := Key = D_Grid_Column;
               Got_Start   : Boolean := False;
               Start_Line  : Natural := 0;
            begin
               for J in V'Range loop
                  if V (J) = '/' then
                     Slash_Pos := J;
                     exit;
                  end if;
               end loop;
               if Slash_Pos > 0 then
                  --  "start / end" or "start / span N"
                  declare
                     Left  : constant String := Trimmed (V (V'First .. Slash_Pos - 1));
                     Right : constant String := Lower (Trimmed (V (Slash_Pos + 1 .. V'Last)));
                  begin
                     if Parse_Integer (Left, Start_Val) and then Start_Val > 0 then
                        Got_Start := True;
                        Start_Line := Natural (Start_Val);
                        if Is_Col then
                           Take (Prop_Grid_Column,
                                 Intern (Grid_Column_Value (Start_Val)));
                        else
                           Take (Prop_Grid_Row,
                                 Intern (Grid_Row_Value (Start_Val)));
                        end if;
                     end if;
                     if Right'Length > 5
                       and then Right (Right'First .. Right'First + 3) = "span"
                       and then Is_Whitespace (Right (Right'First + 4))
                     then
                        if Parse_Natural (Right (Right'First + 5 .. Right'Last), Span_Val)
                          and then Span_Val > 0
                        then
                           if Is_Col then
                              Take (Prop_Grid_Column_Span,
                                    Intern (Grid_Column_Span_Value (Span_Val)));
                           else
                              Take (Prop_Grid_Row_Span,
                                    Intern (Grid_Row_Span_Value (Span_Val)));
                           end if;
                        end if;
                     elsif Got_Start and then Is_Col and then Parse_Integer (Right, Start_Val)
                       and then Start_Val = -1
                     then
                        --  To the last line, however many columns there are.
                        Take (Prop_Grid_Column_Span,
                              Intern (Grid_Span_To_End));
                     elsif Got_Start and then Parse_Integer (Right, Start_Val) then
                        --  "start / end_line" -> span = end - start
                        if Start_Val > Integer (Start_Line) then
                           if Is_Col then
                              Take (Prop_Grid_Column_Span,
                                    Intern (Grid_Column_Span_Value
                                              (Start_Val
                                               - Integer (Start_Line))));
                           else
                              Take (Prop_Grid_Row_Span,
                                    Intern (Grid_Row_Span_Value
                                              (Start_Val
                                               - Integer (Start_Line))));
                           end if;
                        end if;
                     end if;
                  end;
               else
                  --  No slash: "N" or "span N"
                  if LV'Length > 5
                    and then LV (LV'First .. LV'First + 3) = "span"
                    and then Is_Whitespace (LV (LV'First + 4))
                  then
                     if Parse_Natural (LV (LV'First + 5 .. LV'Last), Span_Val)
                       and then Span_Val > 0
                     then
                        if Is_Col then
                           Take (Prop_Grid_Column_Span,
                                 Intern (Grid_Column_Span_Value (Span_Val)));
                        else
                           Take (Prop_Grid_Row_Span,
                                 Intern (Grid_Row_Span_Value (Span_Val)));
                        end if;
                     end if;
                  elsif Parse_Integer (V, Start_Val) and then Start_Val > 0 then
                     if Is_Col then
                        Take (Prop_Grid_Column,
                              Intern (Grid_Column_Value (Start_Val)));
                     else
                        Take (Prop_Grid_Row,
                              Intern (Grid_Row_Value (Start_Val)));
                     end if;
                  elsif LV = "auto" then
                     --  The initial value: both fields auto.
                     if Is_Col then
                        Take (Prop_Grid_Column, Intern (Grid_Column_Value (0)));
                        Take (Prop_Grid_Column_Span, Intern (Grid_Column_Span_Value (1)));
                     else
                        Take (Prop_Grid_Row, Intern (Grid_Row_Value (0)));
                        Take (Prop_Grid_Row_Span, Intern (Grid_Row_Span_Value (1)));
                     end if;
                  end if;
               end if;
            end;
         end if;
      elsif Key = D_Outline_Width then
         if Parse_Line_Width (V, LVal) then Take (Prop_Outline_Width, Intern (To_Length (LVal))); else Bad_Value; end if;
      elsif Key = D_Outline_Color then
         if Parse_Color (V, CVal) then Take (Prop_Outline_Color, Intern (CVal)); else Bad_Value; end if;
      elsif Key = D_Outline_Style then
         if LV = "none" then Take (Prop_Outline_Style, Intern (Outline_None));
         elsif LV = "solid" then Take (Prop_Outline_Style, Intern (Outline_Solid));
         elsif LV = "dashed" then Take (Prop_Outline_Style, Intern (Outline_Dashed));
         elsif LV = "dotted" then Take (Prop_Outline_Style, Intern (Outline_Dotted));
         else
            Bad_Value;
         end if;
      elsif Key = D_Outline_Offset then
         if Parse_Length (V, LVal) then Take (Prop_Outline_Offset, Intern (To_Length (LVal))); else Bad_Value; end if;
      elsif Key = D_Outline then
         declare
            Tokens : Token_Vectors.Vector;
            Tok_L  : Parsed_Length;
            Tok_C  : Color_Value;
            --  Held here rather than written as they are read: one
            --  token the grammar cannot read costs the declaration, and
            --  tools/css_to_ada.py stops at the first such token.
            Style_Val : Outline_Style_Kind := Outline_None;
            Width_Val : Parsed_Length;
            Color_Val : Color_Value;
            Has_Style, Has_Width, Has_Color : Boolean := False;
            Read_All : Boolean := True;
         begin
            Split_Whitespace_Tokens (V, Tokens);
            for T of Tokens loop
               declare
                  Tok : constant String := To_String (T);
                  Tok_Low : constant String := Lower (Tok);
               begin
                  if Tok_Low = "none" then
                     Style_Val := Outline_None;
                     Has_Style := True;
                  elsif Tok_Low = "solid" then
                     Style_Val := Outline_Solid;
                     Has_Style := True;
                  elsif Tok_Low = "dashed" then
                     Style_Val := Outline_Dashed;
                     Has_Style := True;
                  elsif Tok_Low = "dotted" then
                     Style_Val := Outline_Dotted;
                     Has_Style := True;
                  elsif Parse_Color (Tok, Tok_C) then
                     Color_Val := Tok_C;
                     Has_Color := True;
                  elsif Parse_Line_Width (Tok, Tok_L) then
                     Width_Val := Tok_L;
                     Has_Width := True;
                  else
                     Read_All := False;
                  end if;
               end;
            end loop;

            --  An omitted longhand is reset to its initial value.
            if Read_All
              and then (Has_Style or else Has_Width or else Has_Color)
            then
               if Has_Style then
                  Take (Prop_Outline_Style, Intern (Style_Val));
               else
                  Clear_Property (Slots, Prop_Outline_Style);
               end if;
               if Has_Width then
                  Take (Prop_Outline_Width,
                        Intern (To_Length (Width_Val)));
               else
                  Clear_Property (Slots, Prop_Outline_Width);
               end if;
               if Has_Color then
                  Take (Prop_Outline_Color, Intern (Color_Val));
               else
                  Clear_Property (Slots, Prop_Outline_Color);
               end if;
            else
               Bad_Value;
            end if;
         end;
      elsif Key = D_Box_Shadow then
         --  One shadow is held: of a list, the first.
         if Parse_Box_Shadow (First_List_Item (V), Shadow_Val) then
            Take (Prop_Box_Shadow, Intern (Shadow_Val));
         else
            Bad_Value;
         end if;
      elsif Key = D_Transition then
         declare
            T : Transition_Spec;
         begin
            if Parse_Transition (V, T) then
               Take (Prop_Transition, Intern (T));
            else
               Bad_Value;
            end if;
         end;
      end if;

   --  A declaration carrying a value its property cannot hold is one
   --  declaration to drop, not a sheet to refuse. Parse_Rules guards the
   --  whole parse in one handler, so without this a single such value
   --  costs every rule in the file and the caller is told only that the
   --  sheet failed. The ranges that are known are checked above, where
   --  the value can be dropped knowingly and the rest of the declaration
   --  still applied; this stands behind them for the next property added
   --  without one.
   --
   --  Constraint_Error alone, because that is what a value outside its
   --  type raises. Anything else -- storage exhausted, a bug in a parse
   --  helper -- is not a property of the stylesheet and is left to
   --  travel.
   exception
      when Constraint_Error =>
         null;
   end Read_Declaration;

   --  The properties a quirks-mode document reads a number in as a px
   --  length (CSS Values 4 appendix C): not their shorthands, nor the
   --  logical sides.
   function Quirky_Length (K : Decl_Name) return Boolean is
     (K in D_Border_Width | D_Border_Top_Width | D_Border_Right_Width
         | D_Border_Bottom_Width | D_Border_Left_Width
         | D_Top | D_Right | D_Bottom | D_Left
         | D_Font_Size | D_Vertical_Align | D_Border_Spacing | D_Background_Position
         | D_Width | D_Height | D_Min_Width | D_Max_Width | D_Min_Height | D_Max_Height
         | D_Margin | D_Margin_Top | D_Margin_Right | D_Margin_Bottom | D_Margin_Left
         | D_Padding | D_Padding_Top | D_Padding_Right | D_Padding_Bottom | D_Padding_Left);

   --  The properties whose lengths a negative amount makes invalid: the
   --  sizes, paddings, border and outline widths, radii, gaps, grid
   --  tracks, a flex basis, font sizes, line heights and mask sizes. tools/css_spec.py's
   --  NON_NEGATIVE_PROPERTIES is the widget sheet's part of them.
   function Non_Negative_Length (K : Decl_Name) return Boolean is
     (K in D_Padding | D_Padding_Top | D_Padding_Right | D_Padding_Bottom | D_Padding_Left
         | D_Padding_Block | D_Padding_Block_End | D_Padding_Block_Start
         | D_Padding_Inline | D_Padding_Inline_End | D_Padding_Inline_Start
         | D_Border | D_Border_Top | D_Border_Right | D_Border_Bottom | D_Border_Left
         | D_Border_Width | D_Border_Top_Width | D_Border_Right_Width
         | D_Border_Bottom_Width | D_Border_Left_Width
         | D_Border_Radius | D_Border_Top_Left_Radius | D_Border_Top_Right_Radius
         | D_Border_Bottom_Right_Radius | D_Border_Bottom_Left_Radius | D_Border_Spacing
         | D_Outline | D_Outline_Width
         | D_Width | D_Height | D_Min_Width | D_Max_Width | D_Min_Height | D_Max_Height
         | D_Gap | D_Row_Gap | D_Column_Gap | D_Grid_Gap | D_Grid_Row_Gap | D_Grid_Column_Gap
         | D_Grid | D_Grid_Auto_Columns | D_Grid_Auto_Rows | D_Grid_Template
         | D_Grid_Template_Columns | D_Grid_Template_Rows
         | D_Flex | D_Flex_Basis | D_Font | D_Font_Size | D_Line_Height | D_Mask_Size
         | D_Background_Size);

   --  Whether the last declaration Apply_Declaration read named a value
   --  its document's arena refused (Adi.Value_Arenas.Max_Arena_Bytes).
   --  Such a declaration is dropped, as an invalid one is. Its slots are
   --  written as it is read, which keeps the order values are interned
   --  in. Once the arena has refused a value it is at its budget, and
   --  each declaration's slots are kept before it is read and put back
   --  on a refusal (Declaration_Restored); the first refusal finds none
   --  kept, and its caller reads the slots again without it -- a rule
   --  from its other declarations, once for the arena, a lone
   --  declaration as empty. A rule's work stays linear in its
   --  declarations, and a document under its budget pays nothing.
   Declaration_Refused  : Boolean := False;
   Declaration_Restored : Boolean := False;

   --  Read_Declaration into a document's arena, the refusal noted.
   procedure Read_Into_Arena (Slots    : in out Rule_Slots;
                              Selector : String;
                              Name     : String;
                              Value    : String)
     with No_Inline;

   procedure Read_Into_Arena (Slots    : in out Rule_Slots;
                              Selector : String;
                              Name     : String;
                              Value    : String)
   is
      Arena  : constant Arenas.Value_Arena := Arenas.Target;
      Before : constant Natural := Arenas.Refusals (Arena);
   begin
      if Before = 0 then
         Read_Declaration (Slots, Selector, Name, Value);
         Declaration_Refused := Arenas.Refusals (Arena) /= Before;
      else
         declare
            Kept : constant Rule_Slots := Slots;
         begin
            Read_Declaration (Slots, Selector, Name, Value);
            Declaration_Refused := Arenas.Refusals (Arena) /= Before;
            if Declaration_Refused then
               Slots := Kept;
               Declaration_Restored := True;
            end if;
         end;
      end if;
   end Read_Into_Arena;

   --  Read_Declaration, with what Parse_Length refuses set from the
   --  property and the sheet.
   procedure Apply_Declaration (Slots    : in out Rule_Slots;
                                Selector : String;
                                Name     : String;
                                Value    : String)
   is
      Key : constant Decl_Name := Decl_Of (Lower (Trimmed (Name)));
   begin
      --  A number is one of the SVG stroke lengths' values in itself.
      Refuse_Unitless := (Document_Sheet
        and then not (Quirks_Mode and then Quirky_Length (Key))
        and then Key not in D_Stroke_Width | D_Stroke_Dasharray | D_Stroke_Dashoffset)
        or else Key in D_Grid | D_Grid_Auto_Columns .. D_Grid_Auto_Rows
                     | D_Grid_Template .. D_Grid_Template_Rows;
      Refuse_Negative := Non_Negative_Length (Key);
      Declaration_Refused := False;
      Declaration_Waits := False;
      Declaration_Restored := False;
      if Adi.Build_Profile.Is_Development then
         Declarations_Read := Declarations_Read + 1;
      end if;
      if Document_Sheet and then Arenas.Target in Arenas.Arena_Number then
         Read_Into_Arena (Slots, Selector, Name, Value);
      else
         Read_Declaration (Slots, Selector, Name, Value);
      end if;
      Refuse_Unitless := False;
      Refuse_Negative := False;
   exception
      when others =>
         Refuse_Unitless := False;
         Refuse_Negative := False;
         raise;
   end Apply_Declaration;

   --  Slots read again from a rule's Kept declarations, those naming
   --  var() left to the cascade as when first read: what a refused
   --  declaration wrote goes, taken out of Kept first.
   procedure Read_Again
     (Slots    : in out Rule_Slots;
      Kept     : Declaration_Vectors.Vector;
      Selector : String) is
   begin
      Slots := Empty_Rule_Slots;
      for D of Kept loop
         declare
            Value : constant String := To_String (D.Value);
         begin
            if Fix.Index (Lower (Value), "var(") = 0 then
               Apply_Declaration (Slots, Selector, To_String (D.Name), Value);
            end if;
         end;
      end loop;
   end Read_Again;

   ---------------------------------------------------------------------------
   --  Custom Property Preprocessing (var(), :root, @property)
   ---------------------------------------------------------------------------

   function Var_Lookup
     (Vars : Variable_Maps.Map;
      Name : String) return String
   is
      Position : constant Variable_Maps.Cursor := Vars.Find (Name);
   begin
      return (if Variable_Maps.Has_Element (Position)
              then To_String (Variable_Maps.Element (Position)) else "");
   end Var_Lookup;

   function Has_Variable
     (Vars : Variable_Maps.Map;
      Name : String) return Boolean is (Vars.Contains (Name));

   procedure Set_Variable
     (Vars  : in out Variable_Maps.Map;
      Name  : String;
      Value : String) is
   begin
      Vars.Include (Name, To_Unbounded_String (Value));
   end Set_Variable;

   function Find_Var_End (CSS : String; Start : Positive) return Natural is
      Depth : Natural := 1;
      I     : Positive := Start;
   begin
      while I <= CSS'Last loop
         if CSS (I) = '(' then
            Depth := Depth + 1;
         elsif CSS (I) = ')' then
            Depth := Depth - 1;
            if Depth = 0 then
               return I;
            end if;
         end if;
         I := I + 1;
      end loop;
      return 0;
   end Find_Var_End;

   --  CSS with its var()s replaced from Vars; Fits False, with "" for
   --  the text, as soon as the text would pass Limit characters.
   function Resolve_Var_References
     (CSS   : String;
      Vars  : Variable_Maps.Map;
      Limit : Natural;
      Fits  : out Boolean) return String
   is
      package Capped_Text is new Adi.Capped.Strings (Limit);

      Current : Capped_Text.Capped_String;
   begin
      Fits := Current.Append (CSS);
      if not Fits then
         return "";
      end if;
      for Iteration in 1 .. Max_Var_Passes loop
         declare
            Input   : constant String := Current.To_String;
            Output  : Capped_Text.Capped_String;
            I       : Positive := Input'First;
            Changed : Boolean := False;

            --  Output with Piece after it, while within Limit.
            function Add (Piece : String) return Boolean is
            begin
               Fits := Output.Append (Piece);
               return Fits;
            end Add;
         begin
            while I <= Input'Last loop
               if I + 3 <= Input'Last
                 and then Input (I .. I + 3) = "var("
                 and then (I = Input'First
                           or else (not Char.Is_Alphanumeric (Input (I - 1))
                                    and then Input (I - 1) /= '_'
                                    and then Input (I - 1) /= '-'))
               then
                  declare
                     End_Pos : constant Natural := Find_Var_End (Input, I + 4);
                  begin
                     if End_Pos = 0 then
                        if not Add (Input (I .. Input'Last)) then
                           return "";
                        end if;
                        I := Input'Last + 1;
                     else
                        declare
                           Inner     : constant String := Input (I + 4 .. End_Pos - 1);
                           Comma_Pos : Natural := 0;
                           Depth     : Natural := 0;
                        begin
                           for J in Inner'Range loop
                              if Inner (J) = '(' then
                                 Depth := Depth + 1;
                              elsif Inner (J) = ')' then
                                 Depth := Depth - 1;
                              elsif Inner (J) = ',' and then Depth = 0 then
                                 Comma_Pos := J;
                                 exit;
                              end if;
                           end loop;

                           declare
                              Var_Name : constant String :=
                                (if Comma_Pos > 0
                                 then Trimmed (Inner (Inner'First .. Comma_Pos - 1))
                                 else Trimmed (Inner));
                              Fallback : constant String :=
                                (if Comma_Pos > 0
                                 then Trimmed (Inner (Comma_Pos + 1 .. Inner'Last))
                                 else "");
                           begin
                              if not Add (if Has_Variable (Vars, Var_Name)
                                          then Var_Lookup (Vars, Var_Name)
                                          elsif Comma_Pos > 0 then Fallback
                                          else Input (I .. End_Pos))
                              then
                                 return "";
                              end if;
                              Changed := Changed
                                or else Has_Variable (Vars, Var_Name) or else Comma_Pos > 0;
                           end;
                        end;
                        I := End_Pos + 1;
                     end if;
                  end;
               else
                  if not Add (Input (I .. I)) then
                     return "";
                  end if;
                  I := I + 1;
               end if;
            end loop;

            Current := Output;
            exit when not Changed;
         end;
      end loop;
      return Current.To_String;
   end Resolve_Var_References;

   function Resolve_Var_References
     (CSS  : String;
      Vars : Variable_Maps.Map) return String
   is
      Fits : Boolean;
   begin
      return Resolve_Var_References (CSS, Vars, Natural'Last, Fits);
   end Resolve_Var_References;

   function Resolve_Variable_Map
     (Vars : Variable_Maps.Map) return Variable_Maps.Map
   is
      Result : Variable_Maps.Map := Vars;
   begin
      for Position in Result.Iterate loop
         Result.Replace_Element
           (Position,
            To_Unbounded_String
              (Resolve_Var_References (To_String (Result (Position)), Vars)));
      end loop;
      return Result;
   end Resolve_Variable_Map;

   function Extract_At_Property_Blocks (CSS : String) return String is
      Result : Unbounded_String;
      I      : Positive := CSS'First;
   begin
      while I <= CSS'Last loop
         if I + 8 <= CSS'Last
           and then CSS (I .. I + 8) = "@property"
         then
            declare
               Open  : Natural := 0;
               Close : Natural := 0;
            begin
               for J in I + 9 .. CSS'Last loop
                  if CSS (J) = '{' then
                     Open := J;
                     exit;
                  end if;
               end loop;
               if Open > 0 then
                  for J in Open + 1 .. CSS'Last loop
                     if CSS (J) = '}' then
                        Close := J;
                        exit;
                     end if;
                  end loop;
               end if;
               if Close > 0 then
                  I := Close + 1;
               else
                  Append (Result, CSS (I));
                  I := I + 1;
               end if;
            end;
         else
            Append (Result, CSS (I));
            I := I + 1;
         end if;
      end loop;
      return To_String (Result);
   end Extract_At_Property_Blocks;

   procedure Collect_At_Property_Defaults
     (CSS  : String;
      Vars : in out Variable_Maps.Map)
   is
      I : Positive := CSS'First;
   begin
      while I <= CSS'Last loop
         if I + 8 <= CSS'Last
           and then CSS (I .. I + 8) = "@property"
         then
            declare
               Open  : Natural := 0;
               Close : Natural := 0;
               Name_Start : Natural := 0;
               Name_End   : Natural := 0;
            begin
               for J in I + 9 .. CSS'Last loop
                  if not Is_Whitespace (CSS (J)) then
                     Name_Start := J;
                     exit;
                  end if;
               end loop;
               if Name_Start > 0 then
                  for J in Name_Start .. CSS'Last loop
                     if Is_Whitespace (CSS (J)) or else CSS (J) = '{' then
                        Name_End := J - 1;
                        exit;
                     end if;
                  end loop;
               end if;
               for J in I + 9 .. CSS'Last loop
                  if CSS (J) = '{' then
                     Open := J;
                     exit;
                  end if;
               end loop;
               if Open > 0 then
                  for J in Open + 1 .. CSS'Last loop
                     if CSS (J) = '}' then
                        Close := J;
                        exit;
                     end if;
                  end loop;
               end if;
               if Close > 0 and then Name_Start > 0 and then Name_End >= Name_Start then
                  declare
                     Var_Name : constant String := CSS (Name_Start .. Name_End);
                     Body_Str : constant String := CSS (Open + 1 .. Close - 1);
                     IV_Key   : constant String := "initial-value";
                     Lowered  : constant String := Lower (Body_Str);
                     IV_Pos   : constant Natural := Fix.Index (Lowered, IV_Key);
                     --  IV_Pos is relative to Lowered'First; convert to
                     --  Body_Str's index space in case bounds differ.
                     IV_Abs   : constant Natural :=
                       (if IV_Pos > 0
                        then Body_Str'First + (IV_Pos - Lowered'First)
                        else 0);
                  begin
                     if IV_Abs > 0 then
                        declare
                           Colon : Natural := 0;
                           Semi  : Natural := 0;
                        begin
                           for J in IV_Abs + IV_Key'Length .. Body_Str'Last loop
                              if Body_Str (J) = ':' then
                                 Colon := J;
                                 exit;
                              end if;
                           end loop;
                           if Colon > 0 then
                              Semi := Declaration_End (Body_Str, Colon + 1);
                              if Semi = 0 then
                                 Semi := Body_Str'Last + 1;
                              end if;
                              Set_Variable (Vars, Var_Name,
                                Trimmed (Body_Str (Colon + 1 .. Semi - 1)));
                           end if;
                        end;
                     end if;
                  end;
                  I := Close + 1;
               else
                  I := I + 1;
               end if;
            end;
         else
            I := I + 1;
         end if;
      end loop;
   end Collect_At_Property_Defaults;

   function Extract_Root_Block
     (CSS  : String;
      Vars : in out Variable_Maps.Map;
      Root_Declarations : in out Unbounded_String) return String
   is
      --  Find :root { ... } blocks, extract custom properties into Vars,
      --  collect normal declarations for later metadata parsing, and remove
      --  the blocks from CSS.
      Result : Unbounded_String;
      I      : Positive := CSS'First;
   begin
      while I <= CSS'Last loop
         if I + 4 <= CSS'Last
           and then CSS (I .. I + 4) = ":root"
         then
            declare
               Open  : Natural := 0;
               Close : Natural := 0;
            begin
               for J in I + 5 .. CSS'Last loop
                  if CSS (J) = '{' then
                     Open := J;
                     exit;
                  end if;
               end loop;
               if Open > 0 then
                  for J in Open + 1 .. CSS'Last loop
                     if CSS (J) = '}' then
                        Close := J;
                        exit;
                     end if;
                  end loop;
               end if;
               if Close > 0 then
                  declare
                     Body_Str : constant String := CSS (Open + 1 .. Close - 1);
                     Decl_Pos : Positive := Body_Str'First;
                  begin
                     while Decl_Pos <= Body_Str'Last loop
                        while Decl_Pos <= Body_Str'Last
                          and then (Is_Whitespace (Body_Str (Decl_Pos))
                                    or else Body_Str (Decl_Pos) = ';')
                        loop
                           Decl_Pos := Decl_Pos + 1;
                        end loop;
                        exit when Decl_Pos > Body_Str'Last;

                        declare
                           Decl_End : constant Natural :=
                             Declaration_End (Body_Str, Decl_Pos);
                           Decl : constant String :=
                             (if Decl_End = 0
                              then Trimmed (Body_Str (Decl_Pos .. Body_Str'Last))
                              else Trimmed (Body_Str (Decl_Pos .. Decl_End - 1)));
                           Sep : constant Natural := Fix.Index (Decl, ":");
                        begin
                           if Sep > 0 then
                              declare
                                 Prop_Name  : constant String :=
                                   Trimmed (Decl (Decl'First .. Sep - 1));
                                 Prop_Value : constant String :=
                                   Trimmed (Decl (Sep + 1 .. Decl'Last));
                              begin
                                 if Prop_Name'Length >= 2
                                   and then Prop_Name (Prop_Name'First .. Prop_Name'First + 1) = "--"
                                 then
                                    Set_Variable (Vars, Prop_Name, Prop_Value);
                                 else
                                    Append (Root_Declarations, Prop_Name);
                                    Append (Root_Declarations, ": ");
                                    Append (Root_Declarations, Prop_Value);
                                    Append (Root_Declarations, ";");
                                    Append (Root_Declarations, ASCII.LF);
                                 end if;
                              end;
                           end if;

                           if Decl_End = 0 then
                              Decl_Pos := Body_Str'Last + 1;
                           else
                              Decl_Pos := Decl_End + 1;
                           end if;
                        end;
                     end loop;
                  end;
                  I := Close + 1;
               else
                  Append (Result, CSS (I));
                  I := I + 1;
               end if;
            end;
         else
            Append (Result, CSS (I));
            I := I + 1;
         end if;
      end loop;
      return To_String (Result);
   end Extract_Root_Block;

   function Strip_Non_Root_Custom_Properties (CSS : String) return String is
      Result : Unbounded_String;
      I      : Positive := CSS'First;
   begin
      while I <= CSS'Last loop
         declare
            Open : constant Natural := Fix.Index (CSS, "{", From => I);
         begin
            --  What follows the last block, kept: the rest of a rule a
            --  nested block left open, or a statement.
            if Open = 0 then
               Append (Result, CSS (I .. CSS'Last));
               exit;
            end if;
            declare
               Close : constant Natural := Fix.Index (CSS, "}", From => Open + 1);
            begin
               if Close = 0 then
                  Append (Result, CSS (I .. CSS'Last));
                  return To_String (Result);
               end if;
               Append (Result, CSS (I .. Open));
               declare
                  Body_Str : constant String := CSS (Open + 1 .. Close - 1);
                  Decl_Pos : Positive := Body_Str'First;
               begin
                  while Decl_Pos <= Body_Str'Last loop
                     while Decl_Pos <= Body_Str'Last
                       and then (Is_Whitespace (Body_Str (Decl_Pos))
                                 or else Body_Str (Decl_Pos) = ';')
                     loop
                        Append (Result, Body_Str (Decl_Pos));
                        Decl_Pos := Decl_Pos + 1;
                     end loop;
                     exit when Decl_Pos > Body_Str'Last;

                     declare
                        Decl_End : constant Natural :=
                          Declaration_End (Body_Str, Decl_Pos);
                        Decl_Str : constant String :=
                          (if Decl_End = 0
                           then Body_Str (Decl_Pos .. Body_Str'Last)
                           else Body_Str (Decl_Pos .. Decl_End));
                        Name_End : Natural := 0;
                     begin
                        for J in Decl_Str'Range loop
                           if Decl_Str (J) = ':' then
                              Name_End := J - 1;
                              exit;
                           end if;
                        end loop;
                        declare
                           Is_Custom : Boolean := False;
                        begin
                           if Name_End > 0 then
                              declare
                                 Prop_Name : constant String :=
                                   Trimmed (Decl_Str (Decl_Str'First .. Name_End));
                              begin
                                 Is_Custom := Prop_Name'Length >= 2
                                   and then Prop_Name
                                     (Prop_Name'First .. Prop_Name'First + 1) = "--";
                              end;
                           end if;
                           if not Is_Custom then
                              Append (Result, Decl_Str);
                           end if;
                        end;

                        if Decl_End = 0 then
                           Decl_Pos := Body_Str'Last + 1;
                        else
                           Decl_Pos := Decl_End + 1;
                        end if;
                     end;
                  end loop;
               end;
               Append (Result, '}');
               I := Close + 1;
            end;
         end;
      end loop;
      return To_String (Result);
   end Strip_Non_Root_Custom_Properties;

   --  The report of a :root declaration's ignored !important, built on
   --  the heap: no frame holds text sized by the sheet.
   procedure Importance_Ignored (Name : String) with No_Inline;

   procedure Importance_Ignored (Name : String) is
      Message : Unbounded_String;
   begin
      Append (Message, "css: !important for '");
      Append_Shown (Message, Name);
      Append (Message, "' in ':root' has no effect in a widget stylesheet;"
                       & " the declaration applies without it");
      Report (To_String (Message));
   end Importance_Ignored;

   --  Intern_Styles False answers the font size alone and leaves
   --  Root_Styles empty: a caller that never reads them has no reason to
   --  leave a rule set and a style in the stores for the process.
   procedure Build_Root_Metadata
     (Root_CSS      : String;
      Metadata      : in out Stylesheet_Metadata;
      Intern_Styles : Boolean)
   is
      Pos     : Positive := Root_CSS'First;
      Working : Adi.Widget.Part_Style_Array := Adi.Widget.Empty_Part_Styles;
      Root    : Style_Definition;
      --  The declarations land in one rule set and it is interned once,
      --  so the store holds the block rather than every prefix of it.
      Base    : Rule_Slots;
      Touched : Boolean := False;
   begin
      if Root_CSS'Length = 0 then
         return;
      end if;

      Working := Metadata.Root_Styles;
      Root := Definition (Working (Main_Part).Style);
      Base := Slots_Of (Root.Base);

      while Pos <= Root_CSS'Last loop
         while Pos <= Root_CSS'Last
           and then (Is_Whitespace (Root_CSS (Pos))
                     or else Root_CSS (Pos) = ';')
         loop
            Pos := Pos + 1;
         end loop;
         exit when Pos > Root_CSS'Last;

         declare
            Decl_End : constant Natural := Declaration_End (Root_CSS, Pos);
            Decl     : constant String :=
              (if Decl_End = 0
               then Trimmed (Root_CSS (Pos .. Root_CSS'Last))
               else Trimmed (Root_CSS (Pos .. Decl_End - 1)));
            Sep      : constant Natural := Fix.Index (Decl, ":");
         begin
            --  border-box sizing sets nothing, here as in a rule.
            if Sep > 0
              and then not Widget_Border_Box (Decl (Decl'First .. Sep - 1),
                                              Decl (Sep + 1 .. Decl'Last))
            then
               declare
                  Prop_Name  : constant String :=
                    Trimmed (Decl (Decl'First .. Sep - 1));
                  Written    : constant String :=
                    Trimmed (Decl (Sep + 1 .. Decl'Last));
                  Bang       : constant Natural := Important_Mark (Written);
                  --  A function result, kept where it is returned: a
                  --  value may be as long as its sheet.
                  function Plain_Value return String is
                    (if Bang = 0 then Written
                     else Trimmed (Written (Written'First .. Bang - 1)));
                  Prop_Value : constant String := Plain_Value;
               begin
                  --  !important as in a rule: reported, the value applied.
                  if Bang > 0 then
                     Importance_Ignored (Prop_Name);
                  end if;
                  Metadata.Has_Root_Style := True;
                  Touched := True;
                  Apply_Declaration (Base, ":root", Prop_Name, Prop_Value);
                  if Lower (Prop_Name) = "font-size" then
                     Intern_Lines (Base);
                     if State_Of (Base, Prop_Font_Size) = Valued then
                        Metadata.Has_Root_Font_Size := True;
                        Metadata.Root_Font_Size :=
                          Length_Of (Value_Of (Base, Prop_Font_Size));
                     end if;
                  end if;
               end;
            end if;

            if Decl_End = 0 then
               Pos := Root_CSS'Last + 1;
            else
               Pos := Decl_End + 1;
            end if;
         end;
      end loop;

      if Touched and then Intern_Styles then
         Root.Base := Intern_Rules (Base);
         Working (Main_Part) := (Style => Intern (Root), Enabled => True);
         Metadata.Root_Styles := Working;
      elsif not Intern_Styles then
         --  Root_Styles is empty, so nothing may report that there are
         --  any. The font size stands on its own.
         Metadata.Has_Root_Style := False;
      end if;
   end Build_Root_Metadata;

   function Preprocess_Custom_Properties
     (CSS           : String;
      Vars          : out Variable_Maps.Map;
      Metadata      : out Stylesheet_Metadata;
      Intern_Styles : Boolean) return String
   is
      Step1      : constant String := Strip_Comments (CSS);
      Root_Decls : Unbounded_String;
      Resolved   : Variable_Maps.Map;
      Root_CSS   : Unbounded_String;
   begin
      Vars.Clear;
      Metadata := (others => <>);

      Collect_At_Property_Defaults (Step1, Vars);
      declare
         Step2 : constant String := Extract_At_Property_Blocks (Step1);
         Step3 : constant String := Extract_Root_Block (Step2, Vars, Root_Decls);
         Step4 : constant String := Strip_Non_Root_Custom_Properties (Step3);
      begin
         Resolved := Resolve_Variable_Map (Vars);
         Vars := Resolved;
         Root_CSS := To_Unbounded_String
           (Resolve_Var_References (To_String (Root_Decls), Resolved));
         Build_Root_Metadata (To_String (Root_CSS), Metadata, Intern_Styles);
         return Resolve_Var_References (Step4, Resolved);
      end;
   end Preprocess_Custom_Properties;

   ---------------------------------------------------------------------------
   --  Nesting (CSS Nesting 1)
   ---------------------------------------------------------------------------

   --  Past the literal at I of S -- a string, an unquoted url(), an
   --  escape -- or I itself; never past Last + 1.
   function Past_Literal (S : String; I, Last : Positive) return Positive is
     (Positive'Min (Adi.CSS_Media.Literal_At (S, I).Stop, Last + 1));

   --  The "}" closing the block whose "{" is at Open, no later than
   --  Last; Last + 1 when the block runs on to the end.
   function Block_Close (S : String; Open, Last : Positive) return Positive is
      Depth : Natural := 1;
      I     : Positive := Open + 1;
   begin
      while I <= Last loop
         declare
            Past : constant Positive := Past_Literal (S, I, Last);
         begin
            if Past > I then
               I := Past;
            else
               if S (I) = '{' then
                  Depth := Depth + 1;
               elsif S (I) = '}' then
                  Depth := Depth - 1;
                  if Depth = 0 then
                     return I;
                  end if;
               end if;
               I := I + 1;
            end if;
         end;
      end loop;
      return Last + 1;
   end Block_Close;

   --  The first ";", "{" or "}" at or after From and no later than Last
   --  outside literals, parentheses and brackets; Last + 1 when none.
   function Item_End (S : String; From, Last : Positive) return Positive is
      Depth : Natural := 0;
      I     : Positive := From;
   begin
      while I <= Last loop
         declare
            Past : constant Positive := Past_Literal (S, I, Last);
         begin
            if Past > I then
               I := Past;
            else
               if S (I) in '(' | '[' then
                  Depth := Depth + 1;
               elsif S (I) in ')' | ']' then
                  Depth := (if Depth > 0 then Depth - 1 else 0);
               elsif Depth = 0 and then S (I) in ';' | '{' | '}' then
                  return I;
               end if;
               I := I + 1;
            end if;
         end;
      end loop;
      return Last + 1;
   end Item_End;

   --  Whether S (First .. Last) holds a "{" outside literals.
   function Has_Block (S : String; First, Last : Natural) return Boolean is
      I : Natural := First;
   begin
      while I <= Last loop
         declare
            Past : constant Positive := Past_Literal (S, I, Last);
         begin
            if Past > I then
               I := Past;
            elsif S (I) = '{' then
               return True;
            else
               I := I + 1;
            end if;
         end;
      end loop;
      return False;
   end Has_Block;

   --  The selectors of a list, split at its commas outside literals,
   --  parentheses and brackets, each trimmed; empty ones left out.
   procedure Split_Selector_List (Text : String; Items : out Token_Vectors.Vector) is
      Depth : Natural := 0;
      Start : Positive := Text'First;
      I     : Positive := Text'First;

      procedure Take (Last : Natural) is
         Item : constant String := Trimmed (Text (Start .. Last));
      begin
         if Item'Length > 0 then
            Items.Append (To_Unbounded_String (Item));
         end if;
      end Take;
   begin
      Items.Clear;
      while I <= Text'Last loop
         declare
            Past : constant Positive := Past_Literal (Text, I, Text'Last);
         begin
            if Past > I then
               I := Past;
            else
               if Text (I) in '(' | '[' then
                  Depth := Depth + 1;
               elsif Text (I) in ')' | ']' then
                  Depth := (if Depth > 0 then Depth - 1 else 0);
               elsif Depth = 0 and then Text (I) = ',' then
                  Take (I - 1);
                  Start := I + 1;
               end if;
               I := I + 1;
            end if;
         end;
      end loop;
      if Start <= Text'Last then
         Take (Text'Last);
      end if;
   end Split_Selector_List;

   --  Whether Item holds the nesting selector, an "&" outside literals.
   function Has_Nesting_Selector (Item : String) return Boolean is
      I : Positive := Item'First;
   begin
      while I <= Item'Last loop
         declare
            Past : constant Positive := Past_Literal (Item, I, Item'Last);
         begin
            if Past > I then
               I := Past;
            elsif Item (I) = '&' then
               return True;
            else
               I := I + 1;
            end if;
         end;
      end loop;
      return False;
   end Has_Nesting_Selector;

   --  Whether an "&" in Item is followed by what would make a type
   --  selector of it -- a name character, an escape, "*" or "|" -- which
   --  CSS Nesting 1 3.1 refuses: a type selector comes first in its
   --  compound, so "&div" and "&-x" are invalid.
   function Nesting_Selector_Typed (Item : String) return Boolean is
      I : Positive := Item'First;
   begin
      while I <= Item'Last loop
         declare
            Past : constant Positive := Past_Literal (Item, I, Item'Last);
         begin
            if Past > I then
               I := Past;
            else
               if Item (I) = '&' and then I < Item'Last
                 and then (Item (I + 1) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9'
                                         | '-' | '_' | '*' | '|' | '\'
                           or else Character'Pos (Item (I + 1)) >= 128)
               then
                  return True;
               end if;
               I := I + 1;
            end if;
         end;
      end loop;
      return False;
   end Nesting_Selector_Typed;

   --  Item with each "&" outside literals replaced: by Parent where it
   --  opens the item and Leading_Parent says the parent may stand there
   --  as written, else by Elsewhere. Elsewhere empty refuses an "&"
   --  that does not open the item: False.
   function Replace_Nesting
     (Item           : String;
      Parent         : String;
      Leading_Parent : Boolean;
      Elsewhere      : String;
      Result         : out Unbounded_String) return Boolean
   is
      I : Positive := Item'First;
   begin
      Result := Null_Unbounded_String;
      while I <= Item'Last loop
         declare
            Past : constant Positive := Past_Literal (Item, I, Item'Last);
         begin
            if Past > I then
               Append (Result, Item (I .. Past - 1));
               I := Past;
            elsif Item (I) = '&' then
               if I = Item'First and then Leading_Parent then
                  Append (Result, Parent);
               elsif Elsewhere'Length = 0 then
                  return False;
               else
                  Append (Result, Elsewhere);
               end if;
               I := I + 1;
            else
               Append (Result, Item (I));
               I := I + 1;
            end if;
         end;
      end loop;
      return True;
   end Replace_Nesting;

   --  A nested rule's selector list, Nested, with its parent's, Parent,
   --  written in. A document's matches as CSS Nesting 1 3.1 has it: an
   --  item without "&" is relative to the parent, a leading combinator
   --  or a descendant one; "&" is :is(Parent), which takes the
   --  specificity of the most specific of the parent's selectors, or
   --  the parent itself where it is one selector and the "&" opens the
   --  item. A widget sheet's selectors have no combinators and no
   --  :is(): each item's "&" is replaced by each of the parent's
   --  selectors in turn, each taking its own specificity, and an item
   --  without "&", or with one the parent's type selector cannot stand
   --  at, is reported and left out. An item with "&" before what would
   --  make a type selector of it is invalid in both. False, reported,
   --  where no item is left, or the list would pass
   --  Max_Nested_Selector_Length.
   function Nested_Selector
     (Parent, Nested : String;
      Document       : Boolean;
      Result         : out Unbounded_String) return Boolean
   is
      Parents, Items : Token_Vectors.Vector;
      One            : Unbounded_String;
      --  An item was reported, so the rule's own refusal is not.
      Told           : Boolean := False;

      function Refused return Boolean is
      begin
         if not Told then
            Report
              ("css: the rule '" & Shown (Nested) & "' nested in '" & Shown (Parent)
               & "' cannot be read; it is dropped with the rules in it");
         end if;
         return False;
      end Refused;

      procedure Add (Text : Unbounded_String) is
      begin
         if Length (Result) > 0 then
            Append (Result, ", ");
         end if;
         Append (Result, Text);
      end Add;
   begin
      Result := Null_Unbounded_String;
      --  Either longer, the list would be: refused before any text is
      --  built from them.
      if Parent'Length > Max_Nested_Selector_Length
        or else Nested'Length > Max_Nested_Selector_Length
      then
         return Refused;
      end if;
      Split_Selector_List (Parent, Parents);
      Split_Selector_List (Nested, Items);
      if Parents.Is_Empty then
         return Refused;
      end if;

      for Item_Text of Items loop
         exit when Length (Result) > Max_Nested_Selector_Length;
         declare
            Item : constant String := To_String (Item_Text);
         begin
            if Nesting_Selector_Typed (Item) then
               Told := True;
               Report
                 ("css: '&' in the nested selector '" & Shown (Item) & "' is followed by"
                  & " a type selector, which must come first; it is dropped");
            elsif Document then
               declare
                  Relative : constant String :=
                    (if Has_Nesting_Selector (Item) then Item else "& " & Item);
               begin
                  if Replace_Nesting
                       (Relative,
                        Parent         => To_String (Parents.First_Element),
                        Leading_Parent => Natural (Parents.Length) = 1,
                        Elsewhere      => ":is(" & Trimmed (Parent) & ")",
                        Result         => One)
                  then
                     Add (One);
                  end if;
               end;
            elsif not Has_Nesting_Selector (Item) then
               Told := True;
               Report
                 ("css: the nested selector '" & Shown (Item) & "' in '" & Shown (Parent)
                  & "' wants a combinator, which a widget stylesheet's grammar has none of;"
                  & " it is dropped");
            else
               for P_Text of Parents loop
                  declare
                     P : constant String := To_String (P_Text);
                     --  A type selector opens its compound.
                     Typed : constant Boolean :=
                       P (P'First) not in '.' | '#' | ':' | '[';
                  begin
                     if Replace_Nesting (Item, P, True, (if Typed then "" else P), One) then
                        Add (One);
                     else
                        Told := True;
                        Report
                          ("css: '" & Shown (P) & "' cannot stand where '&' is in '"
                           & Shown (Item) & "'; that selector is dropped");
                     end if;
                  end;
               end loop;
            end if;
         end;
      end loop;
      if Length (Result) not in 1 .. Max_Nested_Selector_Length then
         return Refused;
      end if;
      return True;
   end Nested_Selector;

   --  A rule being read, with its block nested in the one below it.
   type Nesting_Frame is record
      --  Its selector list, its parents written in.
      Selector : Unbounded_String;
      --  Its declarations read since the last rule nested in it.
      Decls    : Unbounded_String;
      --  Its block's last character, and the "}" after it.
      Last     : Natural := 0;
      Close    : Positive := 1;
      --  Its selector written as the sheet wrote it, once, costing
      --  nothing: the outermost rule's first rule.
      Free     : Boolean := False;
      --  Whether a rule of its own has been written for it.
      Wrote    : Boolean := False;
   end record;

   package Nesting_Frame_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Nesting_Frame);

   --  CSS with every style rule nested in another written as a rule of
   --  its own, its parent's selectors in its own (Nested_Selector). A
   --  rule's declarations come before the rules nested in it, and those
   --  after a nested rule follow it as a rule of their own with the
   --  rule's selectors, so the cascade sees them in the order written
   --  (CSS Nesting 1 3.3). A document's sheet has had its nested @media,
   --  @supports and @layer resolved (Adi.CSS_Media.Apply); another
   --  at-rule nested in a rule is dropped, reported in a widget sheet.
   --  A rule past Max_Rule_Nesting deep, one whose selector cannot be
   --  written, and every one once Max_Nesting_Bytes of selector text
   --  has been written are dropped with what they hold. A sheet without
   --  a nested block, or a rule whose block is left open, comes back as
   --  it is.
   function Flatten_Nesting (CSS : String; Document : Boolean) return String is
      Result : Unbounded_String;
      --  Selector text written beyond the sheet's own, every copy
      --  counted, against Max_Nesting_Bytes; once it would pass, nothing
      --  more is written of the rules nested in the sheet.
      Added     : Natural := 0;
      Exhausted : Boolean := False;
      Pos       : Positive := CSS'First;
      Stack     : Nesting_Frame_Vectors.Vector;

      --  Whether Text, of N characters, can be written within
      --  Max_Nesting_Bytes, counting it if so; reported once if not.
      function Charge (N : Natural) return Boolean is
      begin
         if not Exhausted and then N <= Max_Nesting_Bytes - Added then
            Added := Added + N;
            return True;
         end if;
         if not Exhausted then
            Exhausted := True;
            Unsupported_Selectors := Unsupported_Selectors + 1;
            Report
              ("css: nested rules have written Max_Nesting_Bytes of selectors;"
               & " the nested rules left, and the declarations after them, are dropped");
         end if;
         return False;
      end Charge;

      --  The frame's declarations so far, as a rule of its own. In a
      --  widget sheet a rule with none is still written, once, with an
      --  empty block: unnested, it would name its selector all the same.
      procedure Flush (F : in out Nesting_Frame) is
         Has_Decls : Boolean := False;
      begin
         for K in 1 .. Length (F.Decls) loop
            if not Is_Whitespace (Element (F.Decls, K)) and then Element (F.Decls, K) /= ';' then
               Has_Decls := True;
               exit;
            end if;
         end loop;
         if (Has_Decls or else (not Document and then not F.Wrote))
           and then (F.Free or else Charge (Length (F.Selector)))
         then
            F.Free := False;
            F.Wrote := True;
            Append (Result, F.Selector);
            Append (Result, " {");
            Append (Result, F.Decls);
            Append (Result, "}" & ASCII.LF);
         end if;
         F.Decls := Null_Unbounded_String;
      end Flush;

      --  The rule whose prelude is CSS (First .. Open - 1) and whose
      --  block runs from Open to Close, its nested rules flattened.
      procedure Flatten_Rule (First, Open, Close : Positive) is
         I : Positive := Open + 1;
      begin
         Stack.Clear;
         Stack.Append
           (Nesting_Frame'(Selector => To_Unbounded_String (Trimmed (CSS (First .. Open - 1))),
                           Decls    => Null_Unbounded_String,
                           Last     => Close - 1,
                           Close    => Close,
                           Free     => True,
                           Wrote    => False));
         while not Stack.Is_Empty loop
            declare
               --  A copy, written back before the stack changes.
               F : Nesting_Frame := Stack.Last_Element;
            begin
               while I <= F.Last and then (Is_Whitespace (CSS (I)) or else CSS (I) = ';') loop
                  I := I + 1;
               end loop;

               if I > F.Last then
                  Flush (F);
                  I := F.Close + 1;
                  Stack.Delete_Last;
               elsif CSS (I) = '@' then
                  --  An at-rule left nested in the block: a statement to
                  --  its ";" or the block's end, or a block.
                  declare
                     Stop  : constant Positive := Item_End (CSS, I, F.Last);
                     After : constant Positive :=
                       (if Stop <= F.Last and then CSS (Stop) = '{'
                        then Block_Close (CSS, Stop, F.Last) + 1
                        elsif Stop <= F.Last and then CSS (Stop) = ';' then Stop + 1
                        else Stop);
                  begin
                     if not Document then
                        Unsupported_Selectors := Unsupported_Selectors + 1;
                        Report
                          ("css: '" & Shown (Trimmed (CSS (I .. Stop - 1)))
                           & "' nested in a rule is outside a widget stylesheet's grammar;"
                           & " it is dropped");
                     end if;
                     I := Positive'Min (After, F.Last + 1);
                  end;
               else
                  declare
                     Stop : constant Positive := Item_End (CSS, I, F.Last);
                  begin
                     if Stop > F.Last or else CSS (Stop) /= '{' then
                        --  A declaration, or a stray "}" read as the end
                        --  of one.
                        Append (F.Decls, CSS (I .. Stop - 1));
                        Append (F.Decls, ';');
                        I := Stop + 1;
                        Stack.Replace_Element (Stack.Last_Index, F);
                     else
                        declare
                           Inner_Close : constant Positive := Block_Close (CSS, Stop, F.Last);
                           Prelude     : String renames CSS (I .. Stop - 1);
                           Selector    : Unbounded_String;
                        begin
                           --  A rule dropped leaves the declarations either
                           --  side of it one run, so nothing is written for
                           --  it.
                           if Exhausted then
                              I := Inner_Close + 1;
                           elsif Natural (Stack.Length) >= Max_Rule_Nesting then
                              Unsupported_Selectors := Unsupported_Selectors + 1;
                              Report
                                ("css: the rule '" & Shown (Trimmed (Prelude))
                                 & "' is nested past Max_Rule_Nesting; it is dropped"
                                 & " with the rules in it");
                              I := Inner_Close + 1;
                           elsif not Nested_Selector
                               (To_String (F.Selector), Trimmed (Prelude), Document, Selector)
                           then
                              Unsupported_Selectors := Unsupported_Selectors + 1;
                              I := Inner_Close + 1;
                           else
                              Flush (F);
                              Stack.Replace_Element (Stack.Last_Index, F);
                              I := Stop + 1;
                              Stack.Append
                                (Nesting_Frame'(Selector => Selector,
                                                Decls    => Null_Unbounded_String,
                                                Last     => Inner_Close - 1,
                                                Close    => Inner_Close,
                                                Free     => False,
                                                Wrote    => False));
                           end if;
                        end;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end Flatten_Rule;
   begin
      if CSS'Length = 0 then
         return CSS;
      end if;

      while Pos <= CSS'Last loop
         declare
            Stop : constant Positive := Item_End (CSS, Pos, CSS'Last);
         begin
            if Stop > CSS'Last or else CSS (Stop) /= '{' then
               --  A statement, or text no block follows: as it is.
               Append (Result, CSS (Pos .. Natural'Min (Stop, CSS'Last)));
               Pos := Stop + 1;
            else
               declare
                  Close : constant Positive := Block_Close (CSS, Stop, CSS'Last);
                  Start : Positive := Pos;
               begin
                  while Start < Stop and then Is_Whitespace (CSS (Start)) loop
                     Start := Start + 1;
                  end loop;
                  --  A block left open is the parse's to refuse.
                  if CSS (Start) = '@' or else Close > CSS'Last
                    or else not Has_Block (CSS, Stop + 1, Close - 1)
                  then
                     Append (Result, CSS (Pos .. Natural'Min (Close, CSS'Last)));
                  else
                     Append (Result, CSS (Pos .. Start - 1));
                     Flatten_Rule (Start, Stop, Close);
                  end if;
                  Pos := Close + 1;
               end;
            end if;
         end;
      end loop;
      return To_String (Result);
   end Flatten_Nesting;

   function Parse_Rules_Of
     (CSS          : String;
      Out_Rules    : out Parsed_Rule_Vectors.Vector;
      Out_Slots    : in out Rule_Pool;
      Out_Vars     : out Variable_Maps.Map;
      Out_Metadata : out Stylesheet_Metadata;
      Out_Error    : out Unbounded_String;
      Intern_Root  : Boolean;
      Keep_All     : Boolean) return Boolean;

   --  Rules the last parse keeping every selector left out past
   --  Max_Document_Rules, and whether that was ever reported.
   Rules_Left_Out    : Natural := 0;
   Left_Out_Reported : Boolean := False;

   --  A parse that keeps every selector is a document's, and keeps
   --  Max_Document_Rules of them. Each rule's slots go to Out_Slots.
   function Parse_Rules
     (CSS          : String;
      Out_Rules    : out Parsed_Rule_Vectors.Vector;
      Out_Slots    : in out Rule_Pool;
      Out_Vars     : out Variable_Maps.Map;
      Out_Metadata : out Stylesheet_Metadata;
      Out_Error    : out Unbounded_String;
      Intern_Root  : Boolean := True;
      Keep_All     : Boolean := False) return Boolean
   is
      Was : constant Boolean := Document_Sheet;
      OK  : Boolean;
   begin
      Document_Sheet := Keep_All;
      Rules_Left_Out := 0;
      OK := Parse_Rules_Of (CSS, Out_Rules, Out_Slots, Out_Vars, Out_Metadata, Out_Error,
                            Intern_Root, Keep_All);
      Document_Sheet := Was;
      return OK;
   exception
      when others =>
         Document_Sheet := Was;
         raise;
   end Parse_Rules;

   function Parse_Rules_Of
     (CSS          : String;
      Out_Rules    : out Parsed_Rule_Vectors.Vector;
      Out_Slots    : in out Rule_Pool;
      Out_Vars     : out Variable_Maps.Map;
      Out_Metadata : out Stylesheet_Metadata;
      Out_Error    : out Unbounded_String;
      Intern_Root  : Boolean;
      Keep_All     : Boolean) return Boolean
   is
      --  A document's custom properties are its elements', resolved
      --  where they apply: its sheet keeps them as written.
      function Document_Text return String is
         Step1 : constant String := Strip_Comments (CSS);
      begin
         Out_Vars.Clear;
         Out_Metadata := (others => <>);
         Collect_At_Property_Defaults (Step1, Out_Vars);
         return Extract_At_Property_Blocks (Step1);
      end Document_Text;

      function Unnested return String is
        (if Keep_All then Document_Text
         else Preprocess_Custom_Properties (CSS, Out_Vars, Out_Metadata, Intern_Root));

      Clean : constant String := Flatten_Nesting (Unnested, Document => Keep_All);
      Pos : Natural := (if Clean'Length = 0 then 0 else Clean'First);
   begin
      Out_Rules.Clear;
      Out_Error := Null_Unbounded_String;

      if Clean'Length = 0 then
         return True;
      end if;

      while Pos <= Clean'Last loop
         while Pos <= Clean'Last and then Is_Whitespace (Clean (Pos)) loop
            Pos := Pos + 1;
         end loop;
         exit when Pos > Clean'Last;

         --  An at-rule (@media, @supports, @keyframes, @import, ...) is
         --  outside this grammar: reported and passed over whole, a
         --  block with the blocks nested in it, a statement to its ';'.
         --  A document's sheet has had them resolved before it gets here.
         if Clean (Pos) = '@' then
            declare
               Brace : constant Natural := Fix.Index (Clean, "{", From => Pos);
               Semi  : constant Natural := Declaration_End (Clean, Pos);
               Stop  : Natural;
            begin
               if Semi > 0 and then (Brace = 0 or else Semi < Brace) then
                  Stop := Semi;
               elsif Brace = 0 then
                  Stop := Clean'Last;
               else
                  declare
                     Depth : Natural := 0;
                  begin
                     Stop := Clean'Last;
                     for K in Brace .. Clean'Last loop
                        if Clean (K) = '{' then
                           Depth := Depth + 1;
                        elsif Clean (K) = '}' then
                           Depth := Depth - 1;
                           if Depth = 0 then
                              Stop := K;
                              exit;
                           end if;
                        end if;
                     end loop;
                  end;
               end if;
               Unsupported_Selectors := Unsupported_Selectors + 1;
               Report
                 ("css: '"
                  & Shown (Trimmed (Clean (Pos .. (if Brace > 0 and then Brace <= Stop then Brace - 1
                                                   else Stop))))
                  & "' is outside a widget stylesheet's grammar; it is dropped");
               Pos := Stop + 1;
            end;
         else
         declare
            Open_Brace : constant Natural := Fix.Index (Clean, "{", From => Pos);
         begin
            exit when Open_Brace = 0;

            declare
               Selector_Block : constant String := Trimmed (Clean (Pos .. Open_Brace - 1));
               Close_Brace    : constant Natural := Fix.Index (Clean, "}", From => Open_Brace + 1);
            begin
               if Close_Brace = 0 then
                  Out_Error := To_Unbounded_String ("Unclosed CSS block");
                  return False;
               end if;

               declare
                  Props_Block : constant String := Trimmed (Clean (Open_Brace + 1 .. Close_Brace - 1));
                  Sel_Pos : Positive := Selector_Block'First;
               begin
                  --  A block with nothing to select is lost whole, where
                  --  an empty segment beside other selectors leaves them
                  --  carrying it.
                  if Selector_Block'Length = 0 then
                     Unsupported_Selectors := Unsupported_Selectors + 1;
                     Report
                       ("css: a rule wants a selector; the rule is dropped");
                  end if;

                  while Sel_Pos <= Selector_Block'Last loop
                     while Sel_Pos <= Selector_Block'Last and then Is_Whitespace (Selector_Block (Sel_Pos)) loop
                        Sel_Pos := Sel_Pos + 1;
                     end loop;
                     exit when Sel_Pos > Selector_Block'Last;

                     declare
                        --  The comma ending this selector: one outside
                        --  parentheses, brackets and quotes, so
                        --  :is(p, table) and [title="a,b"] stay whole.
                        function Next_Comma return Natural is
                           Depth : Natural := 0;
                           Quote : Character := ' ';
                        begin
                           for K in Sel_Pos .. Selector_Block'Last loop
                              declare
                                 C : constant Character := Selector_Block (K);
                              begin
                                 if Quote /= ' ' then
                                    if C = Quote then
                                       Quote := ' ';
                                    end if;
                                 elsif C = '"' or else C = ''' then
                                    Quote := C;
                                 elsif C = '(' or else C = '[' then
                                    Depth := Depth + 1;
                                 elsif (C = ')' or else C = ']') and then Depth > 0 then
                                    Depth := Depth - 1;
                                 elsif C = ',' and then Depth = 0 then
                                    return K;
                                 end if;
                              end;
                           end loop;
                           return 0;
                        end Next_Comma;
                        Comma : constant Natural := Next_Comma;
                        Sel_Text : constant String :=
                          (if Comma = 0
                           then Trimmed (Selector_Block (Sel_Pos .. Selector_Block'Last))
                           else Trimmed (Selector_Block (Sel_Pos .. Comma - 1)));
                        PS : Parsed_Selector;
                        Sel_Error : Unbounded_String;
                        Rule : Parsed_Rule := (others => <>);
                        --  Rule's and Weighty's slots, as the
                        --  declarations fill them.
                        Rule_Style, Weighty_Style : Rule_Slots;
                     begin
                        if Sel_Text'Length = 0 then
                           --  A stray comma, which the selectors beside
                           --  it carry the block for.
                           null;
                        elsif not Keep_All
                          and then not Parse_Selector (Sel_Text, PS, Sel_Error)
                        then
                           --  A selector the parser passes over is
                           --  reported and dropped; one that names a
                           --  property the application never declared
                           --  takes the sheet with it, so the last good
                           --  one stands.
                           if Length (Sel_Error) > 0 then
                              Out_Error := Sel_Error;
                              return False;
                           end if;
                        else
                           --  Keeping every selector, one the grammar
                           --  here cannot hold is still kept as written,
                           --  quietly, and refuses nothing.
                           if Keep_All then
                              Rule.Text := To_Unbounded_String (Sel_Text);
                              Rule.Has_Sel :=
                                Parse_Selector (Sel_Text, PS, Sel_Error, Quiet => True)
                                and then Length (Sel_Error) = 0;
                           end if;
                           Rule.Sel := PS;

                           declare
                              Decl_Pos : Positive := Props_Block'First;
                              Weighty  : Parsed_Rule := Rule;
                              Weighty_Count : Natural := 0;
                              --  Every declaration but the custom ones, in
                              --  order: a block naming a var(), or taking
                              --  a parent's value, is read whole where it
                              --  applies, so the last declaration of a
                              --  property still wins.
                              Rule_All, Weighty_All : Declaration_Vectors.Vector;
                              Rule_Var, Weighty_Var : Boolean := False;
                           begin
                              Weighty.Important := True;
                              while Decl_Pos <= Props_Block'Last loop
                                 while Decl_Pos <= Props_Block'Last and then
                                   (Is_Whitespace (Props_Block (Decl_Pos)) or else Props_Block (Decl_Pos) = ';')
                                 loop
                                    Decl_Pos := Decl_Pos + 1;
                                 end loop;
                                 exit when Decl_Pos > Props_Block'Last;

                                 declare
                                    Decl_End : constant Natural := Declaration_End (Props_Block, Decl_Pos);
                                    Decl : constant String :=
                                      (if Decl_End = 0
                                       then Trimmed (Props_Block (Decl_Pos .. Props_Block'Last))
                                       else Trimmed (Props_Block (Decl_Pos .. Decl_End - 1)));
                                    Sep : constant Natural := Fix.Index (Decl, ":");
                                 begin
                                    if Sep > 0 then
                                       declare
                                          Value : constant String :=
                                            Trimmed (Decl (Sep + 1 .. Decl'Last));
                                          Bang  : constant Natural := Important_Mark (Value);
                                          --  A function result, kept where it is
                                          --  returned: a value may be as long as its
                                          --  sheet.
                                          function Plain_Value return String is
                                            (if Bang = 0 then Value
                                             else Trimmed (Value (Value'First .. Bang - 1)));
                                          Plain : constant String := Plain_Value;
                                       begin
                                          --  !important wins over the rest of the
                                          --  cascade where a document is
                                          --  cascaded; a widget sheet reads the
                                          --  declaration and has no use for it.
                                          --  border-box sizing goes unsaid.
                                          if Bang > 0 and then not Keep_All
                                            and then not Widget_Border_Box
                                                           (Decl (Decl'First .. Sep - 1), Plain)
                                          then
                                             Report
                                               ("css: !important for '"
                                                & Shown (Trimmed (Decl (Decl'First .. Sep - 1)))
                                                & "' in '" & Shown (Sel_Text)
                                                & "' has no effect in a widget stylesheet;"
                                                & " the declaration applies without it");
                                          end if;
                                          declare
                                             Name : constant String :=
                                               Trimmed (Decl (Decl'First .. Sep - 1));
                                             Custom : constant Boolean :=
                                               Keep_All and then Name'Length > 2
                                               and then Name (Name'First .. Name'First + 1) = "--";
                                             Uses_Var : constant Boolean :=
                                               Keep_All and then Fix.Index (Lower (Plain), "var(") > 0;
                                             Kept : constant Declaration :=
                                               (Name  => To_Unbounded_String
                                                           (if Custom then Name else Lower (Name)),
                                                Value => To_Unbounded_String (Plain));
                                          begin
                                             if Bang > 0 and then Keep_All then
                                                Weighty_Count := Weighty_Count + 1;
                                                if Custom then
                                                   Weighty.Customs.Append (Kept);
                                                else
                                                   Weighty_All.Append (Kept);
                                                   Weighty_Var := Weighty_Var or else Uses_Var;
                                                   if not Uses_Var then
                                                      Apply_Declaration (Weighty_Style, Sel_Text, Name, Plain);
                                                      Weighty_Var := Weighty_Var or else Declaration_Waits;
                                                      if Declaration_Refused then
                                                         Weighty_All.Delete_Last;
                                                         if not Declaration_Restored then
                                                            Read_Again (Weighty_Style, Weighty_All, Sel_Text);
                                                         end if;
                                                      end if;
                                                   end if;
                                                end if;
                                             elsif Custom then
                                                Rule.Customs.Append (Kept);
                                             else
                                                if Keep_All then
                                                   Rule_All.Append (Kept);
                                                   Rule_Var := Rule_Var or else Uses_Var;
                                                end if;
                                                if not Uses_Var then
                                                   Apply_Declaration (Rule_Style, Sel_Text, Name, Plain);
                                                   Rule_Var := Rule_Var or else Declaration_Waits;
                                                   if Declaration_Refused then
                                                      Rule_All.Delete_Last;
                                                      if not Declaration_Restored then
                                                         Read_Again (Rule_Style, Rule_All, Sel_Text);
                                                      end if;
                                                   end if;
                                                end if;
                                             end if;
                                          end;
                                       end;
                                    end if;

                                    if Decl_End = 0 then
                                       Decl_Pos := Props_Block'Last + 1;
                                    else
                                       Decl_Pos := Decl_End + 1;
                                    end if;
                                 end;
                              end loop;

                              if Rule_Var then
                                 Rule.Pending := Rule_All;
                              end if;
                              if Weighty_Var then
                                 Weighty.Pending := Weighty_All;
                              end if;
                              if not Keep_All
                                or else Natural (Out_Rules.Length) < Max_Document_Rules
                              then
                                 Add (Out_Slots, Rule_Style, Rule.Style);
                                 Out_Rules.Append (Rule);
                              else
                                 Rules_Left_Out := Rules_Left_Out + 1;
                              end if;
                              if Weighty_Count > 0 then
                                 if not Keep_All
                                   or else Natural (Out_Rules.Length) < Max_Document_Rules
                                 then
                                    Add (Out_Slots, Weighty_Style, Weighty.Style);
                                    Out_Rules.Append (Weighty);
                                 else
                                    Rules_Left_Out := Rules_Left_Out + 1;
                                 end if;
                              end if;
                           end;
                        end if;

                        if Comma = 0 then
                           Sel_Pos := Selector_Block'Last + 1;
                        else
                           Sel_Pos := Comma + 1;
                        end if;
                     end;
                  end loop;
               end;

               Pos := Close_Brace + 1;
            end;
         end;
         end if;
      end loop;

      return True;
   exception
      when E : others =>
         Out_Error := To_Unbounded_String ("Parse error: " & Ada.Exceptions.Exception_Message (E));
         return False;
   end Parse_Rules_Of;

   function Find_Selector_Index (Impl : Stylesheet_Impl;
                                 Kind : Selector_Kind;
                                 Name : String) return Natural is
      use Selector_Index_Maps;
      C : constant Cursor :=
        Impl.Selector_Index (Kind).Find (Lower (Trimmed (Name)));
   begin
      return (if Has_Element (C) then Element (C) else 0);
   end Find_Selector_Index;

   function Ensure_Selector (Impl    : in out Stylesheet_Impl;
                             Working : in out Part_Style_Vectors.Vector;
                             Kind    : Selector_Kind;
                             Name    : String) return Positive is
      Key : constant String := Lower (Trimmed (Name));
      Idx : constant Natural := Find_Selector_Index (Impl, Kind, Key);
   begin
      if Idx > 0 then
         return Positive (Idx);
      end if;

      Impl.Selectors.Append (New_Item => Empty_Selector_Style);
      Working.Append (New_Item => Empty_Part_Styles);
      declare
         Sel : Selector_Style renames
           Impl.Selectors.Reference (Impl.Selectors.Last_Index).Element.all;
      begin
         Sel.Kind := Kind;
         Sel.Name := To_Unbounded_String (Key);
      end;
      Impl.Selector_Index (Kind).Insert
        (Key, Positive (Impl.Selectors.Last_Index));
      return Positive (Impl.Selectors.Last_Index);
   end Ensure_Selector;

   procedure Build_Styles (Impl : in out Stylesheet_Impl;
                           Rules : Parsed_Rule_Vectors.Vector;
                           Slots : Rule_Pool;
                           Success : out Boolean) is
      Saved       : Selector_Style_Vectors.Vector;
      Saved_Index : Selector_Index_Array;

      --  What each selector has so far, published to Impl.Selectors when
      --  the whole build has succeeded. A failed build leaves the
      --  selectors it started with.
      Working : Part_Style_Vectors.Vector;
   begin
      Selector_Style_Vectors.Move (Target => Saved, Source => Impl.Selectors);
      for K in Selector_Kind loop
         Selector_Index_Maps.Move
           (Target => Saved_Index (K), Source => Impl.Selector_Index (K));
      end loop;
      Success := True;

      Build_Loop :
      for R of Rules loop
         declare
            Idx : constant Positive :=
              Ensure_Selector (Impl, Working, R.Sel.Kind, To_String (R.Sel.Name));
            C   : Part_Style_Array renames Working.Reference (Idx).Element.all;
            W   : Style_Definition := Definition (C (R.Sel.Part).Style);
            Rule_Index : Natural := 0;
         begin
            if R.Sel.Has_State then
               for I in 1 .. W.Rule_Count loop
                  if W.Rules (I).Selector = R.Sel.Selector then
                     Rule_Index := I;
                     exit;
                  end if;
               end loop;

               if Rule_Index = 0 then
                  if W.Rule_Count >= Max_Style_Rules then
                     Impl.Last_Error := To_Unbounded_String
                       ("selector '" & To_String (R.Sel.Name)
                        & "' already holds" & Max_Style_Rules'Image
                        & " state rules, no room for "
                        & Selector_Image (R.Sel.Selector));
                     Success := False;
                     exit Build_Loop;
                  end if;

                  Add_Rule (W, (Selector => R.Sel.Selector,
                                Style    => Intern_Rules (Slots_Of (Slots, R.Style)),
                                Priority => 0));
               else
                  declare
                     L : Rule_Slots := Slots_Of (W.Rules (Rule_Index).Style);
                  begin
                     Merge_Into (L, Slots, R.Style);
                     W.Rules (Rule_Index).Style := Intern_Rules (L);
                  end;
               end if;
            else
               declare
                  L : Rule_Slots := Slots_Of (W.Base);
               begin
                  Merge_Into (L, Slots, R.Style);
                  W.Base := Intern_Rules (L);
               end;
            end if;

            C (R.Sel.Part) := (Style => Intern (W), Enabled => True);
         end;
      end loop Build_Loop;

      if Success then
         for I in 1 .. Natural (Impl.Selectors.Length) loop
            Impl.Selectors.Reference (I).Element.all.Styles :=
              Working.Constant_Reference (I).Element.all;
         end loop;
         Saved.Clear;
      else
         Selector_Style_Vectors.Move (Target => Impl.Selectors, Source => Saved);
         for K in Selector_Kind loop
            Selector_Index_Maps.Move
              (Target => Impl.Selector_Index (K), Source => Saved_Index (K));
         end loop;
      end if;
   end Build_Styles;

   --  Apply one binding to its widget. Root_Merged_Styles folds in the
   --  :root styles when the target is the current root, so this is also
   --  how a widget sheds them once it is root no longer.
   procedure Apply_Binding (Impl : in out Stylesheet_Impl; B : Binding) is
   begin
      if not Adi.Widget.Is_Valid (B.Target) then
         return;
      end if;

      declare
         Idx : constant Natural :=
           Find_Selector_Index (Impl, B.Kind, Text_Of (B.Name));
         R   : constant Adi.Widget.Widget_Ref :=
           Adi.Widget.Borrow (B.Target);
      begin
         if Idx = 0 then
            Set_Part_Styles
              (R.Ptr.all,
               Root_Merged_Styles (Impl, B.Target, Empty_Part_Styles));
         else
            declare
               Sel : Selector_Style renames
                 Impl.Selectors.Reference (Positive (Idx)).Element.all;
            begin
               Set_Part_Styles
                 (R.Ptr.all,
                  Root_Merged_Styles (Impl, B.Target, Sel.Styles));
            end;
         end if;
      end;
   end Apply_Binding;

   --  Restyle one widget from what it is currently bound under.
   --  Root_Merged_Styles answers whether it is the root, so this both
   --  grants and withdraws the :root styles.
   procedure Restyle (Impl : in out Stylesheet_Impl;
                      H    : Adi.Widget.Widget_Handle)
   is
      use Binding_Maps;
      C : constant Cursor := Impl.Effective.Find (H);
   begin
      if not Adi.Widget.Is_Valid (H) then
         return;
      end if;

      if Has_Element (C) then
         Apply_Binding (Impl, Element (C));
         return;
      end if;

      --  Nothing bound: the widget has only what this stylesheet put on
      --  it, which is the :root styles and only while it is the root.
      --  Handing the role away takes them back rather than leaving the
      --  widget styled as a root it no longer is.
      declare
         R : constant Adi.Widget.Widget_Ref := Adi.Widget.Borrow (H);
      begin
         if Impl.Root_Target = H then
            Apply_Metadata_To_Widget (Impl.Metadata, R.Ptr.all);
         else
            Set_Part_Styles (R.Ptr.all, Empty_Part_Styles);
         end if;
      end;
   end Restyle;

   procedure Reapply_Bindings (Impl : in out Stylesheet_Impl) is
   begin
      if Adi.Widget.Is_Valid (Impl.Root_Target) then
         declare
            R : constant Adi.Widget.Widget_Ref :=
              Adi.Widget.Borrow (Impl.Root_Target);
         begin
            Apply_Metadata_To_Widget (Impl.Metadata, R.Ptr.all);
         end;
      end if;

      --  Each widget is styled from its own binding, so order across
      --  targets carries nothing and hash order serves.
      declare
         Held : constant Binding_Vectors.Vector := Snapshot (Impl.Effective);
      begin
         for B of Held loop
            Apply_Binding (Impl, B);
         end loop;
      end;
   end Reapply_Bindings;

   procedure Load_String (Sheet       : in out Stylesheet;
                          CSS_Content : String;
                          Success     : out Boolean) is
      Rules    : Parsed_Rule_Vectors.Vector;
      Slots    : Rule_Pool;
      Vars     : Variable_Maps.Map;
      Metadata : Stylesheet_Metadata;
      Err      : Unbounded_String;
   begin
      Ensure_Impl (Sheet);

      if not Parse_Rules (CSS_Content, Rules, Slots, Vars, Metadata, Err) then
         Impl_Of (Sheet).Last_Error := Err;
         Success := False;
         return;
      end if;

      Build_Styles (Impl_Of (Sheet).all, Rules, Slots, Success);
      if Success then
         Impl_Of (Sheet).Metadata := Metadata;
         Impl_Of (Sheet).Variables := Vars;
         Impl_Of (Sheet).Last_Error := Null_Unbounded_String;
         Reapply_Bindings (Impl_Of (Sheet).all);
      end if;
   end Load_String;

   procedure Load_File (Sheet   : in out Stylesheet;
                        Path    : String;
                        Success : out Boolean) is
      File : Ada.Text_IO.File_Type;
      Buf  : Unbounded_String;
   begin
      Ensure_Impl (Sheet);

      if not Ada.Directories.Exists (Path) then
         Impl_Of (Sheet).Last_Error := To_Unbounded_String ("CSS file not found: " & Path);
         Success := False;
         return;
      end if;

      Impl_Of (Sheet).Source_Path := To_Unbounded_String (Path);

      Ada.Text_IO.Open (File => File,
                        Mode => Ada.Text_IO.In_File,
                        Name => Path);
      while not Ada.Text_IO.End_Of_File (File) loop
         Append (Buf, Ada.Text_IO.Get_Line (File));
         Append (Buf, ASCII.LF);
      end loop;
      Ada.Text_IO.Close (File);

      Load_String (Sheet, To_String (Buf), Success);
      if Success then
         Impl_Of (Sheet).Last_Modified := Ada.Directories.Modification_Time (Path);
      end if;
   exception
      when E : others =>
         if Ada.Text_IO.Is_Open (File) then
            Ada.Text_IO.Close (File);
         end if;
         Impl_Of (Sheet).Last_Error := To_Unbounded_String
           ("Failed to load CSS file: " & Ada.Exceptions.Exception_Message (E));
         Success := False;
   end Load_File;

   procedure Reload_If_Changed (Sheet    : in out Stylesheet;
                                Reloaded : out Boolean;
                                Success  : out Boolean) is
      Path : constant String := To_String (Impl_Of (Sheet).Source_Path);
      Mod_Time : Ada.Calendar.Time;
   begin
      Ensure_Impl (Sheet);
      Reloaded := False;
      Success := True;

      if Path = "" then
         return;
      end if;

      if not Ada.Directories.Exists (Path) then
         Impl_Of (Sheet).Last_Error := To_Unbounded_String ("CSS file not found: " & Path);
         Success := False;
         return;
      end if;

      Mod_Time := Ada.Directories.Modification_Time (Path);
      if Mod_Time > Impl_Of (Sheet).Last_Modified then
         Load_File (Sheet, Path, Success);
         Reloaded := Success;
      end if;
   end Reload_If_Changed;

   function Has (Sheet : Stylesheet;
                 Kind : Selector_Kind;
                 Name : String) return Boolean is
   begin
      if Impl_Of (Sheet) = null then
         return False;
      end if;
      return Find_Selector_Index (Impl_Of (Sheet).all, Kind, Name) > 0;
   end Has;

   function Has_Class (Sheet : Stylesheet; Class_Name : String) return Boolean is
   begin
      return Has (Sheet, Class_Selector, Class_Name);
   end Has_Class;

   function Has_Id (Sheet : Stylesheet; Id_Name : String) return Boolean is
   begin
      return Has (Sheet, Id_Selector, Id_Name);
   end Has_Id;

   function Has_Tag (Sheet : Stylesheet; Tag_Name : String) return Boolean is
   begin
      return Has (Sheet, Tag_Selector, Tag_Name);
   end Has_Tag;

   function Styles_For (Sheet : Stylesheet;
                        Kind  : Selector_Kind;
                        Name  : String) return Part_Style_Array is
      Idx : Natural := 0;
   begin
      if Impl_Of (Sheet) = null then
         return Empty_Part_Styles;
      end if;

      Idx := Find_Selector_Index (Impl_Of (Sheet).all, Kind, Name);
      if Idx = 0 then
         return Empty_Part_Styles;
      end if;

      return Impl_Of (Sheet).Selectors (Positive (Idx)).Styles;
   end Styles_For;

   function Styles_For_Scanned
     (Sheet : Stylesheet;
      Kind  : Selector_Kind;
      Name  : String) return Part_Style_Array
   is
      Key : constant String := Lower (Trimmed (Name));
   begin
      if Impl_Of (Sheet) = null then
         return Empty_Part_Styles;
      end if;

      for I in 1 .. Natural (Impl_Of (Sheet).Selectors.Length) loop
         if Impl_Of (Sheet).Selectors (I).Kind = Kind
           and then To_String (Impl_Of (Sheet).Selectors (I).Name) = Key
         then
            return Impl_Of (Sheet).Selectors (I).Styles;
         end if;
      end loop;

      return Empty_Part_Styles;
   end Styles_For_Scanned;

   function Styles_For_Class (Sheet : Stylesheet;
                              Class_Name : String) return Part_Style_Array is
   begin
      return Styles_For (Sheet, Class_Selector, Class_Name);
   end Styles_For_Class;

   function Styles_For_Id (Sheet : Stylesheet;
                           Id_Name : String) return Part_Style_Array is
   begin
      return Styles_For (Sheet, Id_Selector, Id_Name);
   end Styles_For_Id;

   function Styles_For_Tag (Sheet : Stylesheet;
                            Tag_Name : String) return Part_Style_Array is
   begin
      return Styles_For (Sheet, Tag_Selector, Tag_Name);
   end Styles_For_Tag;

   function Styles_For (Sheet : Stylesheet;
                        Class_Name : String) return Part_Style_Array is
   begin
      return Styles_For_Class (Sheet, Class_Name);
   end Styles_For;

   function Get_Metadata (Sheet : Stylesheet) return Stylesheet_Metadata is
   begin
      if Impl_Of (Sheet) = null then
         return (others => <>);
      end if;
      return Impl_Of (Sheet).Metadata;
   end Get_Metadata;

   function Has_Custom_Property (Sheet : Stylesheet; Name : String) return Boolean is
   begin
      if Impl_Of (Sheet) = null then
         return False;
      end if;
      return Has_Variable (Impl_Of (Sheet).Variables, Trimmed (Name));
   end Has_Custom_Property;

   function Get_Custom_Property (Sheet : Stylesheet; Name : String) return String is
   begin
      if Impl_Of (Sheet) = null then
         return "";
      end if;
      return Var_Lookup (Impl_Of (Sheet).Variables, Trimmed (Name));
   end Get_Custom_Property;

   procedure Apply_Root_Metadata
     (Sheet : Stylesheet;
      W     : in out Adi.Widget.Widget'Class) is
   begin
      if Impl_Of (Sheet) = null then
         return;
      end if;
      Apply_Metadata_To_Widget (Impl_Of (Sheet).Metadata, W);
   end Apply_Root_Metadata;

   procedure Bind_Root_Metadata
     (Sheet : in out Stylesheet;
      W     : access Adi.Widget.Widget'Class) is
   begin
      Ensure_Impl (Sheet);
      if W = null then
         return;
      end if;

      declare
         Prev     : constant Adi.Widget.Widget_Handle :=
           Impl_Of (Sheet).Root_Target;
         Next     : constant Adi.Widget.Widget_Handle :=
           Adi.Widget.Get_Handle (W.all);
      begin
         Impl_Of (Sheet).Root_Target := Next;

         --  Only the root target has :root merged into its styles, so
         --  handing the role over changes the widget losing it and the
         --  one taking it, and no other binding. Each is restyled from
         --  its own binding, so neither loses its selectors.
         if Prev /= Next then
            Restyle (Impl_Of (Sheet).all, Prev);
         end if;
         Restyle (Impl_Of (Sheet).all, Next);
      end;
   end Bind_Root_Metadata;

   procedure Bind_Root_Metadata
     (Sheet : in out Stylesheet;
      W     : Widget_Handle) is
   begin
      if Adi.Widget.Is_Valid (W) then
         declare
            R : constant Adi.Widget.Widget_Ref := Adi.Widget.Borrow (W);
         begin
            Bind_Root_Metadata (Sheet, R.Ptr);
         end;
      end if;
   end Bind_Root_Metadata;

   procedure Apply (Sheet : Stylesheet;
                    Kind  : Selector_Kind;
                    Name  : String;
                    W     : in out Adi.Widget.Widget'Class) is
      Idx : Natural := 0;
   begin
      --  A sheet that holds nothing -- never loaded, or destroyed --
      --  names no selector and no root, so it styles nothing.
      if Impl_Of (Sheet) = null then
         return;
      end if;

      Idx := Find_Selector_Index (Impl_Of (Sheet).all, Kind, Name);

      if Idx = 0 then
         Set_Part_Styles
           (W,
            Root_Merged_Styles
              (Impl_Of (Sheet).all, Adi.Widget.Get_Handle (W),
               Empty_Part_Styles));
      else
         declare
            Sel : Selector_Style renames
              Impl_Of (Sheet).Selectors.Constant_Reference (Positive (Idx)).Element.all;
         begin
            Set_Part_Styles
              (W,
               Root_Merged_Styles
                 (Impl_Of (Sheet).all, Adi.Widget.Get_Handle (W),
                  Sel.Styles));
         end;
      end if;
   end Apply;

   procedure Apply_Class (Sheet      : Stylesheet;
                          Class_Name : String;
                          W          : in out Adi.Widget.Widget'Class) is
   begin
      Apply (Sheet, Class_Selector, Class_Name, W);
   end Apply_Class;

   procedure Apply_Id (Sheet   : Stylesheet;
                       Id_Name : String;
                       W       : in out Adi.Widget.Widget'Class) is
   begin
      Apply (Sheet, Id_Selector, Id_Name, W);
   end Apply_Id;

   procedure Apply_Tag (Sheet   : Stylesheet;
                        Tag_Name : String;
                        W        : in out Adi.Widget.Widget'Class) is
   begin
      Apply (Sheet, Tag_Selector, Tag_Name, W);
   end Apply_Tag;

   procedure Bind (Sheet : in out Stylesheet;
                   Kind  : Selector_Kind;
                   Name  : String;
                   W     : access Adi.Widget.Widget'Class) is
      Key : constant String := Lower (Trimmed (Name));
      Id  : CSS_Text_Id;
   begin
      Ensure_Impl (Sheet);
      if W = null then
         return;
      end if;

      --  A binding holds its selector as an id, which is the limit this
      --  representation carries: past Max_CSS_Text_Length the store
      --  answers no id, and a binding under one would read back as the
      --  empty selector on every replay -- styling the widget once and
      --  unstyling it at the next reload. Applying such a name still
      --  works, since Apply takes the name itself.
      Id := Intern_Text (Key);
      if Key'Length > 0 and then Id = No_CSS_Text then
         Adi.Log.Error
           ("CSS selector name of" & Natural'Image (Key'Length)
            & " characters is past the" & Natural'Image (Max_CSS_Text_Length)
            & " a binding can hold, so nothing is bound under it: "
            & Key (Key'First .. Key'First + 39) & "...");
         return;
      end if;

      --  One binding per widget, the last one winning.
      Impl_Of (Sheet).Effective.Include
        (Adi.Widget.Get_Handle (W.all),
         Binding'(Kind   => Kind,
                  Name   => Id,
                  Target => Adi.Widget.Get_Handle (W.all)));
      Apply (Sheet, Kind, Key, W.all);
   end Bind;

   procedure Bind_Class (Sheet      : in out Stylesheet;
                         Class_Name : String;
                         W          : access Adi.Widget.Widget'Class) is
   begin
      Bind (Sheet, Class_Selector, Class_Name, W);
   end Bind_Class;

   procedure Bind_Id (Sheet   : in out Stylesheet;
                      Id_Name : String;
                      W       : access Adi.Widget.Widget'Class) is
   begin
      Bind (Sheet, Id_Selector, Id_Name, W);
   end Bind_Id;

   procedure Bind_Tag (Sheet   : in out Stylesheet;
                       Tag_Name : String;
                       W        : access Adi.Widget.Widget'Class) is
   begin
      Bind (Sheet, Tag_Selector, Tag_Name, W);
   end Bind_Tag;

   procedure Bind (Sheet : in out Stylesheet;
                   Kind  : Selector_Kind;
                   Name  : String;
                   W     : Widget_Handle) is
   begin
      if Adi.Widget.Is_Valid (W) then
         declare
            R : constant Adi.Widget.Widget_Ref := Adi.Widget.Borrow (W);
         begin
            Bind (Sheet, Kind, Name, R.Ptr);
         end;
      end if;
   end Bind;

   procedure Bind_Class (Sheet      : in out Stylesheet;
                         Class_Name : String;
                         W          : Widget_Handle) is
   begin
      Bind (Sheet, Class_Selector, Class_Name, W);
   end Bind_Class;

   procedure Bind_Id (Sheet   : in out Stylesheet;
                      Id_Name : String;
                      W       : Widget_Handle) is
   begin
      Bind (Sheet, Id_Selector, Id_Name, W);
   end Bind_Id;

   procedure Bind_Tag (Sheet    : in out Stylesheet;
                       Tag_Name : String;
                       W        : Widget_Handle) is
   begin
      Bind (Sheet, Tag_Selector, Tag_Name, W);
   end Bind_Tag;

   function Get_Last_Error (Sheet : Stylesheet) return String is
   begin
      if Impl_Of (Sheet) = null then
         return "";
      end if;
      return To_String (Impl_Of (Sheet).Last_Error);
   end Get_Last_Error;

   function Get_Source_Path (Sheet : Stylesheet) return String is
   begin
      if Impl_Of (Sheet) = null then
         return "";
      end if;
      return To_String (Impl_Of (Sheet).Source_Path);
   end Get_Source_Path;

   ---------------------------------------------------------------------
   --  Rules, without interning
   ---------------------------------------------------------------------

   procedure Free_Data is new Ada.Unchecked_Deallocation
     (Rule_Sheet_Data, Rule_Sheet_Data_Ptr);

   Rule_Sheets_Held : Natural := 0;

   function Live_Rule_Sheets return Natural is (Rule_Sheets_Held);

   procedure Release (D : in out Rule_Sheet_Data_Ptr) is
   begin
      if D /= null then
         Free_Data (D);
         Rule_Sheets_Held := Rule_Sheets_Held - 1;
      end if;
   end Release;

   function Ensure_Rules (D    : in out Rule_Sheet_Data;
                          Kind : Selector_Kind;
                          Name : String) return Positive
   is
      use Selector_Index_Maps;
      Key : constant String := Lower (Trimmed (Name));
      C   : constant Cursor := D.Index (Kind).Find (Key);
   begin
      if Has_Element (C) then
         return Element (C);
      end if;

      D.Rules.Append (Empty_Span);
      D.Index (Kind).Insert (Key, D.Rules.Last_Index);
      return D.Rules.Last_Index;
   end Ensure_Rules;

   procedure Load_Rules (Sheet       : in out Rule_Sheet;
                         CSS_Content : String;
                         Success     : out Boolean;
                         Report      : Boolean := True;
                         Quirks      : Boolean := False)
   is
      Parsed   : Parsed_Rule_Vectors.Vector;
      Slots    : Rule_Pool;
      Vars     : Variable_Maps.Map;
      Metadata : Stylesheet_Metadata;
      Err      : Unbounded_String;
      Parsed_OK : Boolean;
      Was_Reporting : constant Boolean := Reporting;
      Was_Quirks    : constant Boolean := Quirks_Mode;
   begin
      if Sheet.Data = null then
         Sheet.Data := new Rule_Sheet_Data;
         Rule_Sheets_Held := Rule_Sheets_Held + 1;
      end if;

      --  Nothing is published until the whole parse has succeeded, so a
      --  sheet that fails to load holds what it held, as a Stylesheet
      --  does.
      Reporting := Report;
      Quirks_Mode := Quirks;
      begin
         Parsed_OK := Parse_Rules (CSS_Content, Parsed, Slots, Vars, Metadata, Err,
                                   Intern_Root => False, Keep_All => True);
      exception
         when others =>
            Reporting := Was_Reporting;
            Quirks_Mode := Was_Quirks;
            raise;
      end;
      Reporting := Was_Reporting;
      Quirks_Mode := Was_Quirks;
      if not Parsed_OK then
         Sheet.Data.Last_Error := Err;
         Success := False;
         return;
      end if;

      Sheet.Data.Rules.Clear;
      Sheet.Data.Written.Clear;
      for K in Selector_Kind loop
         Sheet.Data.Index (K).Clear;
      end loop;
      Sheet.Data.Last_Error := Null_Unbounded_String;
      Sheet.Data.Has_Root_Size := Metadata.Has_Root_Font_Size;
      Sheet.Data.Root_Size     := Metadata.Root_Font_Size;
      Sheet.Data.Initial       := Vars;
      Sheet.Data.Left_Out      := Rules_Left_Out;
      if Rules_Left_Out > 0 and then not Left_Out_Reported then
         Left_Out_Reported := True;
         Adi.Log.Warning
           ("css: a document's sheets hold more than" & Max_Document_Rules'Image
            & " rules;" & Rules_Left_Out'Image & " are left out");
      end if;
      --  The parse's slots are the sheet's, the written rules' spans
      --  with them.
      Move (From => Slots, Into => Sheet.Data.Slots);

      for R of Parsed loop
         Sheet.Data.Written.Append
           (Written_Rule'(Selector  => R.Text,
                          Rules     => R.Style,
                          Important => R.Important,
                          Customs   => R.Customs,
                          Pending   => R.Pending));
      end loop;

      --  Each selector's rules, chained in the order written, which is
      --  what settles two declarations of one property, then folded
      --  once each.
      declare
         First, Last : Natural_Vectors.Vector;
         Next        : Natural_Vectors.Vector;
      begin
         Next.Set_Length (Parsed.Length);
         for I in 1 .. Natural (Parsed.Length) loop
            Next.Replace_Element (I, 0);
            declare
               R : Parsed_Rule renames Parsed.Constant_Reference (I).Element.all;
            begin
               if R.Has_Sel then
                  declare
                     Idx : constant Positive :=
                       Ensure_Rules (Sheet.Data.all, R.Sel.Kind, To_String (R.Sel.Name));
                  begin
                     while Natural (First.Length) < Idx loop
                        First.Append (0);
                        Last.Append (0);
                     end loop;
                     --  A part or a state names something no element of
                     --  a document has, so the selector is held and the
                     --  rule is not.
                     if R.Sel.Part = Main_Part and then not R.Sel.Has_State then
                        if First (Idx) = 0 then
                           First.Replace_Element (Idx, I);
                        else
                           Next.Replace_Element (Last (Idx), I);
                        end if;
                        Last.Replace_Element (Idx, I);
                     end if;
                  end;
               end if;
            end;
         end loop;

         for Idx in 1 .. Natural (First.Length) loop
            if First (Idx) /= 0 then
               declare
                  Folded : Rule_Slots;
                  I      : Natural := First (Idx);
                  Span   : Rule_Span;
               begin
                  while I /= 0 loop
                     Merge_Into (Folded, Sheet.Data.Slots, Parsed (I).Style);
                     I := Next (I);
                  end loop;
                  Add (Sheet.Data.Slots, Folded, Span);
                  Sheet.Data.Rules.Replace_Element (Idx, Span);
               end;
            end if;
         end loop;
      end;

      Success := True;
   end Load_Rules;

   overriding procedure Finalize (Sheet : in out Rule_Sheet) is
   begin
      Release (Sheet.Data);
   end Finalize;

   function Has (Sheet : Rule_Sheet;
                 Kind  : Selector_Kind;
                 Name  : String) return Boolean is
     (Sheet.Data /= null
      and then Sheet.Data.Index (Kind).Contains (Lower (Trimmed (Name))));

   function Base_Rules (Sheet : Rule_Sheet;
                        Kind  : Selector_Kind;
                        Name  : String) return Style_Rules is
   begin
      if Sheet.Data = null then
         return Empty_Style;
      end if;

      declare
         use Selector_Index_Maps;
         C : constant Cursor :=
           Sheet.Data.Index (Kind).Find (Lower (Trimmed (Name)));
      begin
         if not Has_Element (C) then
            return Empty_Style;
         end if;
         return Rules_Of (Slots_Of (Sheet.Data.Slots, Sheet.Data.Rules (Element (C))));
      end;
   end Base_Rules;

   function Has_Root_Font_Size (Sheet : Rule_Sheet) return Boolean is
     (Sheet.Data /= null and then Sheet.Data.Has_Root_Size);

   function Root_Font_Size (Sheet : Rule_Sheet) return Length_Value is
     (if Sheet.Data = null then Default_Font_Size else Sheet.Data.Root_Size);

   function Dropped_Rules (Sheet : Rule_Sheet) return Natural is
     (if Sheet.Data = null then 0 else Sheet.Data.Left_Out);

   function Last_Error (Sheet : Rule_Sheet) return String is
     (if Sheet.Data = null then "" else To_String (Sheet.Data.Last_Error));

   function Written_Count (Sheet : Rule_Sheet) return Natural is
     (if Sheet.Data = null then 0 else Natural (Sheet.Data.Written.Length));

   function Written_Selector (Sheet : Rule_Sheet; Index : Positive) return String is
     (To_String (Sheet.Data.Written (Index).Selector));

   function Written_Rules (Sheet : Rule_Sheet; Index : Positive) return Style_Rules is
     (Rules_Of (Written_Slots (Sheet, Index)));

   function Written_Slots (Sheet : Rule_Sheet; Index : Positive) return Rule_Slots is
     (Slots_Of (Sheet.Data.Slots, Sheet.Data.Written (Index).Rules));

   function Written_Important (Sheet : Rule_Sheet; Index : Positive) return Boolean is
     (Sheet.Data.Written (Index).Important);

   function Written_Customs (Sheet : Rule_Sheet; Index : Positive)
     return Declaration_Vectors.Vector is (Sheet.Data.Written (Index).Customs);

   function Written_Pending (Sheet : Rule_Sheet; Index : Positive)
     return Declaration_Vectors.Vector is (Sheet.Data.Written (Index).Pending);

   function Initial_Values (Sheet : Rule_Sheet) return Custom_Property_Maps.Map is
     (if Sheet.Data = null then Custom_Property_Maps.Empty_Map else Sheet.Data.Initial);

   function Substitute_Vars
     (Text   : String;
      Values : Custom_Property_Maps.Map;
      Fits   : out Boolean) return String is
     (Resolve_Var_References (Text, Values, Max_Var_Length, Fits));

   function Declaration_Rules
     (Name, Value : String;
      Quirks      : Boolean := False) return Style_Rules is
     (Rules_Of (Declaration_Slots (Name, Value, Quirks)));

   function Declaration_Slots
     (Name, Value : String;
      Quirks      : Boolean := False) return Rule_Slots
   is
      Slots         : Rule_Slots;
      Was_Document  : constant Boolean := Document_Sheet;
      Was_Reporting : constant Boolean := Reporting;
      Was_Quirks    : constant Boolean := Quirks_Mode;
   begin
      Document_Sheet := True;
      Reporting := False;
      Quirks_Mode := Quirks;
      Apply_Declaration (Slots, "", Name, Value);
      if Declaration_Refused then
         Slots := Empty_Rule_Slots;
      end if;
      Document_Sheet := Was_Document;
      Reporting := Was_Reporting;
      Quirks_Mode := Was_Quirks;
      return Slots;
   exception
      when others =>
         Document_Sheet := Was_Document;
         Reporting := Was_Reporting;
         Quirks_Mode := Was_Quirks;
         raise;
   end Declaration_Slots;

   --  The arena feature queries read their declarations into, opened
   --  the first time a document asks one; Global_Values until then, and
   --  while every arena number is taken (the document's own then).
   Probe_Arena : Arenas.Value_Arena := Arenas.Global_Values;

   function Probe_Values return Arenas.Value_Arena is
   begin
      if not Arenas.Is_Open (Probe_Arena) then
         Probe_Arena := Arenas.Open;
      end if;
      return (if Arenas.Is_Open (Probe_Arena) then Probe_Arena else Arenas.Scope_Values);
   end Probe_Values;

   function Accepts (Name, Value : String) return Boolean is
      P  : constant String := Lower (Trimmed (Name));
      V  : constant String := Trimmed (Value);
      LV : constant String := Lower (V);
      Slots         : Rule_Slots;
      Unsupported   : constant Binding_Counter := Unsupported_Declarations;
      Invalid       : constant Binding_Counter := Invalid_Declarations;
      Was_Document  : constant Boolean := Document_Sheet;
      Was_Reporting : constant Boolean := Reporting;
      Kept          : Boolean;

      --  The probe leaves the process's counts as it found them.
      procedure Restore is
      begin
         Document_Sheet := Was_Document;
         Reporting := Was_Reporting;
         Unsupported_Declarations := Unsupported;
         Invalid_Declarations := Invalid;
      end Restore;
   begin
      if P'Length > 2 and then P (P'First .. P'First + 1) = "--" then
         return True;
      elsif V'Length = 0 or else Decl_Of (P) = Decl_Unknown
        or else LV in "revert" | "revert-layer"
      then
         return False;
      elsif Fix.Index (LV, "var(") > 0 then
         return True;
      end if;
      Document_Sheet := True;
      Reporting := False;
      declare
         --  A document's probe reads into the scratch arena, emptied
         --  after: what it answers depends on no document's budget.
         Probe : Arenas.Write_Scope
           (if Arenas.Target in Arenas.Arena_Number then Probe_Values
            else Arenas.Scope_Values);
         pragma Unreferenced (Probe);
      begin
         Apply_Declaration (Slots, "", P, V);
      end;
      Arenas.Empty (Probe_Arena);
      Kept := Unsupported_Declarations = Unsupported
        and then Invalid_Declarations = Invalid
        and then not Declaration_Refused
        and then (Slot_Count (Slots) > 0 or else LV in "inherit" | "unset");
      Restore;
      return Kept;
   exception
      when Constraint_Error =>
         Arenas.Empty (Probe_Arena);
         Restore;
         return False;
      when others =>
         Arenas.Empty (Probe_Arena);
         Restore;
         raise;
   end Accepts;

begin
   Adi.Widget.Window_Bridge.Install_Destroy_Notice
     (On_Widget_Destroyed'Access);
end Adi.CSS_Parser;
