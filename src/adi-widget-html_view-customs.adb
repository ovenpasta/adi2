--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Strings.Hash;
with Ada.Strings;
with Ada.Strings.Fixed;
with Adi.Capped;
with Adi.CSS_Styles.Rule_Pools;        use Adi.CSS_Styles.Rule_Pools;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.Customs is

   --  A custom property's resolved value.
   package Custom_Values is new Adi.Capped.Strings (Max_Custom_Length);

   procedure Reset_Custom_Sets (Self : in out Html_View) is
      Bytes : Natural := 0;
   begin
      for Position in Self.Doc.Initial_Customs.Iterate loop
         Bytes := Bytes + Custom_Entry_Bytes + Adi.CSS_Parser.Custom_Property_Maps.Key (Position)'Length
           + Length (Adi.CSS_Parser.Custom_Property_Maps.Element (Position));
      end loop;
      Self.Doc.Custom_Sets.Clear;
      Self.Doc.Custom_Memo.Clear;
      Self.Doc.Custom_Sets.Append (Self.Doc.Initial_Customs);
      Self.Doc.Custom_Set_Bytes.Clear;
      Self.Doc.Custom_Set_Bytes.Append (Bytes);
      Self.Doc.Custom_Total := Natural'Min (Bytes, Max_Custom_Total_Bytes);
   end Reset_Custom_Sets;

   function Values_Ref (Self : aliased Html_View; Id : Natural)
     return Custom_Set_Vectors.Constant_Reference_Type is
     (Self.Doc.Custom_Sets.Constant_Reference (Natural'Max (1, Id)));

   --  A declaration left to the cascade, any var() in it replaced from
   --  Values and then read, merged into Into. One Values cannot settle,
   --  or that would pass Max_Var_Length replaced, is unset, as CSS has a
   --  value invalid where it is computed. Beneath as for Merge_Matched.
   procedure Merge_Resolved
     (Self    : in out Html_View;
      Into    : in out Rule_Slots;
      D       : Adi.CSS_Parser.Declaration;
      Values  : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Beneath : access Rule_Slots)
   is
      function Settled return String is
         Fits : Boolean;
         Text : constant String :=
           Adi.CSS_Parser.Substitute_Vars (To_String (D.Value), Values, Fits);
      begin
         if not Fits
           or else (Ada.Strings.Fixed.Index (Text, "(") > 0
                    and then Ada.Strings.Fixed.Index (Lower (Text), "var(") > 0)
         then
            return "unset";
         end if;
         return Text;
      end Settled;

      Name  : constant String := To_String (D.Name);
      Value : constant String := Settled;
      Wide  : constant Boolean :=
        Value'Length <= 7 and then Lower (Value) in "inherit" | "unset";
      Key   : constant String := Name & ":" & Value;
      Found : constant Declaration_Rule_Maps.Cursor := Self.Doc.Declaration_Cache.Find (Key);

      procedure Take (Read : Rule_Span) is
      begin
         if Wide then
            declare
               Names : constant CSS_Property_Set :=
                 Set_Properties (Self.Doc.Declaration_Slots, Read);
            begin
               if (for some P in Names'Range =>
                     Names (P) and then Document_Inherited_Properties (P))
               then
                  for P in Names'Range loop
                     if Names (P) then
                        Remove_Property (Into, P);
                        if Beneath /= null then
                           Remove_Property (Beneath.all, P);
                        end if;
                     end if;
                  end loop;
                  return;
               end if;
            end;
         end if;
         Merge_Into (Into, Self.Doc.Declaration_Slots, Read);
      end Take;
   begin
      if Declaration_Rule_Maps.Has_Element (Found) then
         Take (Declaration_Rule_Maps.Element (Found));
         return;
      end if;
      declare
         --  One that reads as nothing once replaced is dropped: a value
         --  Adi does not read is not always one CSS calls invalid.
         Rules : Rule_Slots :=
           Adi.CSS_Parser.Declaration_Slots (Name, Value, Self.Doc.Mode = Quirks);
         Span  : Rule_Span;
      begin
         --  The parent's reads so too: `initial` names its properties.
         if Wide and then Slot_Count (Rules) = 0 and then Adi.CSS_Parser.Accepts (Name, Value) then
            Rules := Adi.CSS_Parser.Declaration_Slots (Name, "initial");
         end if;
         Intern_Lines (Rules);
         --  All forgotten once Max_Declarations, or keys of
         --  Max_Declaration_Bytes, would be kept.
         if Natural (Self.Doc.Declaration_Cache.Length) >= Max_Declarations
           or else Key'Length > Max_Declaration_Bytes - Self.Doc.Declaration_Bytes
         then
            Self.Doc.Declaration_Cache.Clear;
            Clear (Self.Doc.Declaration_Slots);
            Self.Doc.Declaration_Bytes := 0;
         end if;
         if Key'Length <= Max_Declaration_Bytes then
            Add (Self.Doc.Declaration_Slots, Rules, Span);
            Self.Doc.Declaration_Cache.Insert (Key, Span);
            Self.Doc.Declaration_Bytes := Self.Doc.Declaration_Bytes + Key'Length;
            Take (Span);
         else
            Merge_Into (Into, Rules);
         end if;
      end;
   end Merge_Resolved;

   procedure Merge_Matched
     (Self      : in out Html_View;
      Into      : in out Rule_Slots;
      Hits      : Rule_Index_Vectors.Vector;
      Important : Boolean;
      Values    : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Pseudo    : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo;
      Origin    : Rule_Origin := Any_Origin;
      Beneath   : access Rule_Slots := null)
   is
      use type Adi.HTML_Selectors.Pseudo_Element;
   begin
      for Pass in 1 .. (if Origin = Any_Origin then 2 else 1) loop
         declare
            --  The first pass takes the document's !important rules, or
            --  the default sheet's normal ones.
            From : constant Rule_Origin :=
              (if Origin /= Any_Origin then Origin
               elsif Important = (Pass = 1) then Document_Origin
               else Default_Origin);
         begin
            for R of Hits loop
               if Self.Doc.Sheet_Rules (R).Important = Important
                 and then Self.Doc.Sheet_Rules (R).Pseudo = Pseudo
                 and then (if From = Default_Origin then R <= Self.Doc.Default_Rule_Last
                           else R > Self.Doc.Default_Rule_Last)
               then
                  Merge_Into (Into, Self.Doc.Sheet_Slots, Self.Doc.Sheet_Rules (R).Rules);
                  for D of Self.Doc.Sheet_Rules (R).Pending loop
                     Merge_Resolved (Self, Into, D, Values, Beneath);
                  end loop;
               end if;
            end loop;
         end;
      end loop;
   end Merge_Matched;

   procedure Merge_Settled
     (Self    : in out Html_View;
      Into    : in out Rule_Slots;
      Pending : Adi.CSS_Parser.Declaration_Vectors.Vector;
      Values  : Adi.CSS_Parser.Custom_Property_Maps.Map;
      Beneath : access Rule_Slots := null) is
   begin
      for D of Pending loop
         Merge_Resolved (Self, Into, D, Values, Beneath);
      end loop;
   end Merge_Settled;

   --  How far a custom property's resolution has got, how deep it
   --  reached, and the names an element declares, for Customs_Of.
   type Progress is (Visiting, Valid, Invalid);
   package Progress_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Progress,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
   package Height_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type => String, Element_Type => Natural,
      Hash => Ada.Strings.Hash, Equivalent_Keys => "=");
   package Name_Sets is new Ada.Containers.Indefinite_Ordered_Sets (String);

   --  The custom properties of an element whose parent's are set Parent,
   --  whose rules are Hits, those for Pseudo
   --  alone, and whose style attribute is Inline: Parent's set where it
   --  declares none, changes nothing in it or would take the document
   --  past Max_Custom_Total_Bytes, else a new one. A declared
   --  value has each var() in it replaced: by the value the element has
   --  for the name, else by the fallback. One that cannot be, naming a
   --  property it lacks without a fallback, in a cycle, too long or too
   --  deep, is invalid, and the property keeps the parent's value, as an
   --  unset one does.
   function Customs_Of
     (Self   : in out Html_View;
      Parent : Natural;
      Hits   : Rule_Index_Vectors.Vector;
      Inline : Inline_Style_Cache_Entry;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element)
      return Natural
   is
      use Adi.CSS_Parser;
      use type Adi.HTML_Selectors.Pseudo_Element;

      Declared : Custom_Property_Maps.Map;
      Resolved : Custom_Property_Maps.Map;
      State    : Progress_Maps.Map;
      --  How deep a valid value's resolution reached below it.
      Height   : Height_Maps.Map;
      --  A resolution went past Max_Custom_Depth: every value on its way
      --  gives up, and only the one it started from is invalid.
      Too_Deep : Boolean := False;

      --  What the parent's set holds, what this one may add to it, and
      --  what its valid values have added so far.
      Parent_Bytes : constant Natural :=
        Self.Doc.Custom_Set_Bytes.Element (Natural'Max (1, Parent));
      Available    : constant Natural :=
        Max_Custom_Set_Bytes - Natural'Min (Max_Custom_Set_Bytes, Parent_Bytes);
      Used         : Natural := 0;

      procedure Take (Customs : Declaration_Vectors.Vector) is
      begin
         for D of Customs loop
            Declared.Include (To_String (D.Name), D.Value);
         end loop;
      end Take;

      procedure Take_Rules
        (From : Rule_Index_Vectors.Vector; Important : Boolean; Origin : Rule_Origin) is
      begin
         for R of From loop
            if Self.Doc.Sheet_Rules (R).Important = Important
              and then Self.Doc.Sheet_Rules (R).Pseudo = Pseudo
              and then (if Origin = Default_Origin then R <= Self.Doc.Default_Rule_Last
                        else R > Self.Doc.Default_Rule_Last)
            then
               Take (Self.Doc.Sheet_Rules (R).Customs);
            end if;
         end loop;
      end Take_Rules;

      function Resolve_Name
        (Name : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String;

      --  Text with every var() replaced; OK False when one cannot be.
      --  Level is how deep it is read, Reach the deepest reached.
      function Resolve_Text
        (Text : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String
      is
         Result : Custom_Values.Capped_String;
         I      : Natural := Text'First;
      begin
         if Level > Max_Custom_Depth then
            Too_Deep := True;
         end if;
         if Too_Deep then
            OK := False;
            return "";
         end if;
         Reach := Natural'Max (Reach, Level);
         OK := True;
         while I <= Text'Last loop
            if I + 3 <= Text'Last
              and then Lower (Text (I .. I + 3)) = "var("
              and then (I = Text'First
                        or else Text (I - 1) not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_')
            then
               declare
                  Depth : Natural := 1;
                  J     : Natural := I + 4;
                  Comma : Natural := 0;
               begin
                  while J <= Text'Last and then Depth > 0 loop
                     if Text (J) = '(' then
                        Depth := Depth + 1;
                     elsif Text (J) = ')' then
                        Depth := Depth - 1;
                     elsif Text (J) = ',' and then Depth = 1 and then Comma = 0 then
                        Comma := J;
                     end if;
                     J := J + 1;
                  end loop;
                  if Depth > 0 then
                     OK := False;
                     return "";
                  end if;
                  declare
                     --  J is past the closing parenthesis.
                     Name : constant String :=
                       Ada.Strings.Fixed.Trim
                         (Text (I + 4 .. (if Comma > 0 then Comma - 1 else J - 2)), Ada.Strings.Both);
                     Has_Fallback : constant Boolean := Comma > 0;
                     Name_OK : Boolean;
                     Value   : constant String := Resolve_Name (Name, Level, Reach, Name_OK);
                  begin
                     if Name_OK then
                        if not Result.Append (Value) then
                           OK := False;
                           return "";
                        end if;
                     elsif Has_Fallback and then not Too_Deep then
                        declare
                           Fallback_OK : Boolean;
                           Fallback : constant String :=
                             Resolve_Text
                               (Ada.Strings.Fixed.Trim (Text (Comma + 1 .. J - 2), Ada.Strings.Both),
                                Level + 1, Reach, Fallback_OK);
                        begin
                           if not Fallback_OK or else not Result.Append (Fallback) then
                              OK := False;
                              return "";
                           end if;
                        end;
                     else
                        OK := False;
                        return "";
                     end if;
                  end;
                  I := J;
               end;
            elsif Result.Append (Text (I)) then
               I := I + 1;
            else
               OK := False;
               return "";
            end if;
         end loop;
         return Result.To_String;
      end Resolve_Text;

      --  The element's value for Name: declared here, resolved, else the
      --  parent's; OK False when it has none or it is invalid.
      function Resolve_Name
        (Name : String; Level : Natural; Reach : in out Natural; OK : out Boolean)
         return String is
      begin
         if not Declared.Contains (Name) then
            declare
               From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
            begin
               OK := From_Parent.Contains (Name);
               return (if OK then To_String (From_Parent (Name)) else "");
            end;
         elsif State.Contains (Name) then
            case State (Name) is
               when Valid =>
                  if Level + Height (Name) > Max_Custom_Depth then
                     Too_Deep := True;
                     OK := False;
                     return "";
                  end if;
                  Reach := Natural'Max (Reach, Level + Height (Name));
                  OK := True;
                  return To_String (Resolved (Name));
               when Visiting | Invalid =>
                  --  Visiting again: a cycle, every member of it invalid.
                  State.Include (Name, Invalid);
                  OK := False;
                  return "";
            end case;
         end if;
         State.Include (Name, Visiting);
         declare
            Below : Natural := Level + 1;
            Text  : constant String := Resolve_Text (To_String (Declared (Name)), Level + 1, Below, OK);
         begin
            if Too_Deep then
               --  Settled by a resolution that starts nearer.
               if State (Name) = Visiting then
                  State.Delete (Name);
               end if;
               OK := False;
               return "";
            elsif OK and then State (Name) = Visiting
              and then Custom_Entry_Bytes + Name'Length + Text'Length <= Available - Used
            then
               Used := Used + Custom_Entry_Bytes + Name'Length + Text'Length;
               State.Include (Name, Valid);
               Resolved.Include (Name, To_Unbounded_String (Text));
               Height.Include (Name, Below - Level);
               Reach := Natural'Max (Reach, Below);
               return Text;
            end if;
            State.Include (Name, Invalid);
            OK := False;
            return "";
         end;
      end Resolve_Name;

      Names   : Name_Sets.Set;
      Changed : Boolean := False;
   begin
      --  As the cascade takes declarations: origin first.
      Take_Rules (Hits, False, Default_Origin);
      Take_Rules (Hits, False, Document_Origin);
      Take (Inline.Customs);
      Take_Rules (Hits, True, Document_Origin);
      Take (Inline.Important_Customs);
      Take_Rules (Hits, True, Default_Origin);
      if Declared.Is_Empty then
         return Parent;
      end if;

      --  Each declared name settles, valid or not, in name order; State
      --  records which.
      for Position in Declared.Iterate loop
         Names.Insert (Custom_Property_Maps.Key (Position));
      end loop;
      for Name of Names loop
         declare
            OK    : Boolean;
            Reach : Natural := 0;
            pragma Warnings (Off, OK);
            Ignore : constant String := Resolve_Name (Name, 0, Reach, OK);
            pragma Unreferenced (Ignore);
         begin
            if Too_Deep then
               State.Include (Name, Invalid);
               Too_Deep := False;
            end if;
         end;
      end loop;

      declare
         From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
      begin
         for Position in Resolved.Iterate loop
            declare
               Name : constant String := Custom_Property_Maps.Key (Position);
            begin
               if State (Name) = Valid
                 and then (not From_Parent.Contains (Name)
                           or else From_Parent (Name) /= Resolved (Position))
               then
                  Changed := True;
                  exit;
               end if;
            end;
         end loop;
      end;
      if not Changed then
         return Parent;
      end if;

      declare
         Bytes : Natural := Parent_Bytes;
      begin
         declare
            From_Parent : Custom_Property_Maps.Map renames Values_Ref (Self, Parent).Element.all;
         begin
            for Position in Resolved.Iterate loop
               declare
                  Name : constant String := Custom_Property_Maps.Key (Position);
               begin
                  if State (Name) = Valid then
                     if From_Parent.Contains (Name) then
                        Bytes := Bytes - Natural'Min
                          (Bytes, Custom_Entry_Bytes + Name'Length + Length (From_Parent (Name)));
                     end if;
                     Bytes := Bytes + Custom_Entry_Bytes + Name'Length + Length (Resolved (Position));
                  end if;
               end;
            end loop;
         end;
         --  Past the document's budget the element declares nothing.
         if Bytes > Max_Custom_Total_Bytes - Self.Doc.Custom_Total then
            return Parent;
         end if;
         declare
            Values : Custom_Property_Maps.Map := Values_Ref (Self, Parent).Element.all;
         begin
            for Position in Resolved.Iterate loop
               if State (Custom_Property_Maps.Key (Position)) = Valid then
                  Values.Include (Custom_Property_Maps.Key (Position), Resolved (Position));
               end if;
            end loop;
            Self.Doc.Custom_Sets.Append (Values);
         end;
         Self.Doc.Custom_Set_Bytes.Append (Bytes);
         Self.Doc.Custom_Total := Self.Doc.Custom_Total + Bytes;
         return Natural (Self.Doc.Custom_Sets.Last_Index);
      end;
   end Customs_Of;

   function Custom_Set_Of
     (Self   : in out Html_View;
      Parent : Natural;
      Hits   : Rule_Index_Vectors.Vector;
      Inline : Inline_Style_Cache_Entry;
      Pseudo : Adi.HTML_Selectors.Pseudo_Element := Adi.HTML_Selectors.No_Pseudo)
      return Natural
   is
      use type Adi.HTML_Selectors.Pseudo_Element;

      function Declares (From : Rule_Index_Vectors.Vector) return Boolean is
        (for some R of From =>
           Self.Doc.Sheet_Rules (R).Pseudo = Pseudo
           and then not Self.Doc.Sheet_Rules (R).Customs.Is_Empty);

      Own : constant Boolean :=
        not Inline.Customs.Is_Empty or else not Inline.Important_Customs.Is_Empty;
   begin
      if not Own and then not Declares (Hits) then
         return Parent;
      elsif Own then
         return Customs_Of (Self, Parent, Hits, Inline, Pseudo);
      end if;
      --  From rules alone: the same parent's set and the same rules make
      --  the same set, made once.
      declare
         Key : Unbounded_String := To_Unbounded_String (Parent'Image);
      begin
         for R of Hits loop
            if Self.Doc.Sheet_Rules (R).Pseudo = Pseudo
              and then not Self.Doc.Sheet_Rules (R).Customs.Is_Empty
            then
               Append (Key, R'Image);
            end if;
         end loop;
         declare
            Found : constant Name_Id_Maps.Cursor := Self.Doc.Custom_Memo.Find (To_String (Key));
         begin
            if Name_Id_Maps.Has_Element (Found) then
               return Name_Id_Maps.Element (Found) - 1;
            end if;
         end;
         return Made : constant Natural := Customs_Of (Self, Parent, Hits, Inline, Pseudo) do
            Self.Doc.Custom_Memo.Insert (To_String (Key), Made + 1);
         end return;
      end;
   end Custom_Set_Of;

end Adi.Widget.Html_View.Customs;
