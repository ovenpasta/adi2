--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Bidi_Data;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.Bidi_Prep is

   function Has_Bidi_Text (Text : String) return Boolean is
      use type Adi.Bidi_Data.Bidi_Class;
      I    : Natural := Text'First;
      Code : Natural;
      Size : Positive;
   begin
      while I <= Text'Last loop
         if Character'Pos (Text (I)) < 16#80# then
            I := I + 1;
         else
            Adi.Bidi.Decode (Text, I, Code, Size);
            if Code <= 16#10FFFF#
              and then Adi.Bidi.Algorithm.Class_Of (Adi.Bidi_Data.Code_Point (Code))
                         in Adi.Bidi_Data.R | Adi.Bidi_Data.AL | Adi.Bidi_Data.AN
                          | Adi.Bidi_Data.RLE | Adi.Bidi_Data.RLO | Adi.Bidi_Data.RLI
                          | Adi.Bidi_Data.FSI
            then
               return True;
            end if;
            I := I + Size;
         end if;
      end loop;
      return False;
   end Has_Bidi_Text;

   procedure Note_Directions (Self : in out Html_View) is
      N : constant Natural := Natural (Self.Doc.Nodes.Length);

      function Attribute_Of (E : Positive) return Dir_Attribute is
         Found : Boolean;
      begin
         if Self.Doc.Nodes (E).Kind /= Element_Node then
            return Dir_None;
         end if;
         declare
            Value : constant String :=
              Lower (Trimmed (Find_Attribute
                (To_String (Self.Doc.Nodes (E).Attrs.Raw_Attrs), "dir", Found)));
         begin
            if Found and then Value = "ltr" then
               return Dir_Is_LTR;
            elsif Found and then Value = "rtl" then
               return Dir_Is_RTL;
            elsif (Found and then Value = "auto")
              or else (Self.Doc.Nodes (E).Tag_Name = "bdi"
                       and then Self.Doc.Nodes (E).Namespace = HTML_Namespace)
            then
               return Dir_Auto;
            end if;
            return Dir_None;
         end;
      end Attribute_Of;

      --  Whether the first strong character of E's text is
      --  right-to-left: HTML's contained text auto directionality, which
      --  reads an svg's text too, and skips HTML's script, style and
      --  textarea and elements with a dir.
      function Auto_RTL (E : Positive) return Boolean is
         Stack : Node_Index_Vectors.Vector;
      begin
         for K in reverse 1 .. Natural (Self.Doc.Nodes (E).Children.Length) loop
            Stack.Append (Self.Doc.Nodes (E).Children (K));
         end loop;
         while not Stack.Is_Empty loop
            declare
               C : constant Natural := Stack.Last_Element;
            begin
               Stack.Delete_Last;
               if C /= 0 then
                  case Self.Doc.Nodes (C).Kind is
                     when Text_Node =>
                        case Adi.Bidi.First_Strong (To_String (Self.Doc.Nodes (C).Text)) is
                           when Adi.Bidi.Strong_RTL => return True;
                           when Adi.Bidi.Strong_LTR => return False;
                           when Adi.Bidi.No_Strong  => null;
                        end case;
                     when Element_Node =>
                        if Self.Doc.Directions (C).Attribute = Dir_None
                          and then (Self.Doc.Nodes (C).Namespace /= HTML_Namespace
                                    or else (Self.Doc.Nodes (C).Tag_Name /= "script"
                                             and then Self.Doc.Nodes (C).Tag_Name /= "style"
                                             and then Self.Doc.Nodes (C).Tag_Name /= "textarea"))
                        then
                           for K in reverse 1 .. Natural (Self.Doc.Nodes (C).Children.Length) loop
                              Stack.Append (Self.Doc.Nodes (C).Children (K));
                           end loop;
                        end if;
                     when Break_Node =>
                        null;
                  end case;
               end if;
            end;
         end loop;
         return False;
      end Auto_RTL;

      function Resolve (E : Positive; Parent_RTL : Boolean) return Boolean is
        (case Self.Doc.Directions (E).Attribute is
            when Dir_Is_LTR => False,
            when Dir_Is_RTL => True,
            when Dir_Auto   => Auto_RTL (E),
            when Dir_None   => Parent_RTL);

      Html : Natural := 0;
   begin
      Self.Doc.Directions.Clear;
      Self.Doc.Directions.Set_Length (Ada.Containers.Count_Type (N));
      for E in 1 .. N loop
         Self.Doc.Directions.Replace_Element (E, (Attribute => Attribute_Of (E), RTL => False));
         if Html = 0 and then Self.Doc.Nodes (E).Kind = Element_Node
           and then Self.Doc.Nodes (E).Tag_Name = "html"
           and then Self.Doc.Nodes (E).Namespace = HTML_Namespace
           and then not Self.Doc.Nodes (E).In_SVG
         then
            Html := E;
         end if;
      end loop;
      if N = 0 then
         return;
      end if;
      declare
         Root : constant Natural :=
           (if Html /= 0 and then Self.Doc.Directions (Html).Attribute /= Dir_None then Html
            elsif Self.Doc.Body_Element /= 0
              and then Self.Doc.Directions (Self.Doc.Body_Element).Attribute /= Dir_None
            then Self.Doc.Body_Element
            else 0);
      begin
         Self.Doc.Directions.Reference (1).RTL := Root /= 0 and then Resolve (Root, False);
      end;
      --  A parent comes before its children.
      for E in 2 .. N loop
         declare
            P : constant Natural := Self.Doc.Nodes (E).Parent;
         begin
            Self.Doc.Directions.Reference (E).RTL :=
              Resolve (E, P /= 0 and then Self.Doc.Directions (P).RTL);
         end;
      end loop;
      --  What could need reordering: an svg's content is laid out by
      --  none of it.
      for E in 1 .. N loop
         if not Self.Doc.Nodes (E).In_SVG then
            Self.Doc.Bidi_Dir := Self.Doc.Bidi_Dir or else Self.Doc.Directions (E).RTL;
            if not Self.Doc.Bidi_Text and then Self.Doc.Nodes (E).Kind = Text_Node then
               Self.Doc.Bidi_Text := Has_Bidi_Text (To_String (Self.Doc.Nodes (E).Text));
            end if;
         end if;
      end loop;
   end Note_Directions;

   function Is_RTL_Node (Self : Html_View; E : Positive) return Boolean is
     (if E <= Natural (Self.Doc.Directions.Length) then Self.Doc.Directions (E).RTL
      elsif E <= Natural (Self.Doc.Nodes.Length) and then Self.Doc.Nodes (E).Parent /= 0
      then Is_RTL_Node (Self, Self.Doc.Nodes (E).Parent)
      else not Self.Doc.Directions.Is_Empty and then Self.Doc.Directions (1).RTL);

   procedure Resolve_Own_Levels
     (Text   : String;
      Para   : Bidi_Level;
      Levels : out Level_Byte_Vectors.Vector)
   is
      use Adi.Bidi.Algorithm;
      Count : Natural := 0;
      I     : Natural := Text'First;
      Code  : Natural;
      Size  : Positive;
   begin
      Levels.Clear;
      while I <= Text'Last loop
         Adi.Bidi.Decode (Text, I, Code, Size);
         Count := Count + 1;
         I := I + Size;
      end loop;
      if Count = 0 then
         return;
      end if;
      declare
         Codes_H  : Code_Arrays.Holder (1, Count);
         Codes    : Code_Array renames Codes_H.Data.all;
         Lv_H     : Level_Arrays.Holder (1, Count);
         Lv       : Level_Array renames Lv_H.Data.all;
         Got_Para : Level;
         K        : Natural := 0;
      begin
         I := Text'First;
         while I <= Text'Last loop
            Adi.Bidi.Decode (Text, I, Code, Size);
            K := K + 1;
            Codes (K) := Adi.Bidi_Data.Code_Point (Code);
            I := I + Size;
         end loop;
         Resolve (Codes, (if Para mod 2 = 1 then Given_RTL else Given_LTR), Lv, Got_Para);
         Levels.Reserve_Capacity (Ada.Containers.Count_Type (Text'Length));
         I := Text'First;
         K := 0;
         while I <= Text'Last loop
            Adi.Bidi.Decode (Text, I, Code, Size);
            K := K + 1;
            for B in 1 .. Size loop
               Levels.Append
                 (Level_Byte (Lv (K)) + (if Got_Para = 1 then Bidi_RTL_Para else 0));
            end loop;
            I := I + Size;
         end loop;
      end;
   end Resolve_Own_Levels;

   function Bidi_Possible (Self : Html_View) return Boolean is
     (Self.Doc.Bidi_Text or else Self.Doc.Bidi_Dir or else Self.Doc.Bidi_RTL_Seen);

end Adi.Widget.Html_View.Bidi_Prep;
