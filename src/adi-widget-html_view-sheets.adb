--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings;
with Ada.Strings.Hash;
with Interfaces;
with Ada.Strings.Fixed;
with Adi.Clock;
with Adi.CSS_Styles.Rule_Pools;        use Adi.CSS_Styles.Rule_Pools;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Log;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Customs;     use Adi.Widget.Html_View.Customs;
with Adi.Widget.Html_View.Metrics;     use Adi.Widget.Html_View.Metrics;

with Adi.Widget.Html_View.Documents;

package body Adi.Widget.Html_View.Sheets is

   package Selector_Firsts is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Positive,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   function Read_File (Path : String) return String is
      use Ada.Directories;
      File_Size : constant Natural := Natural (Size (Path));
   begin
      if File_Size = 0 then
         return "";
      end if;
      declare
         subtype Content_String is String (1 .. File_Size);
         F : Ada.Streams.Stream_IO.File_Type;
         S : Ada.Streams.Stream_IO.Stream_Access;
         Result : Content_String;
      begin
         Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
         S := Ada.Streams.Stream_IO.Stream (F);
         Content_String'Read (S, Result);
         Ada.Streams.Stream_IO.Close (F);
         return Result;
      end;
   end Read_File;

   function Load_Text_Resource
     (Self : in out Html_View;
      URI  : String) return String
   is
   begin
      if Self.On_Load_Resource /= null then
         declare
            Self_H : constant Html_View_Handle :=
              Try_As_Html_View (Get_Handle (Widget'Class (Self)));
            Lent   : constant Document_Generation := Documents.Generation (Self.Doc_Owner);
         begin
            return Text : constant String := Self.On_Load_Resource (Self_H, URI) do
               Documents.Check_Unreplaced (Self.Doc_Owner, Lent);
            end return;
         exception
            --  The application's, not the document's (see Fail); an
            --  overflow is the document's depth.
            when Storage_Error =>
               raise;
            when others =>
               Self.Callback_Raised := True;
               raise;
         end;
      end if;

      return "";
   end Load_Text_Resource;

   function Media_Viewport (Self : Html_View) return Adi.CSS_Media.Viewport is
      Main_Style : Resolved_Style renames
        Ref (Get_Resolved_Part_Handle (Self, Main_Part)).all;
      Content    : constant Rectangle := Content_Box (Self.Geometry, Main_Style);
      One_Px     : constant Pixel_Type :=
        Pixel_Type'Max (0.01, Html_Length_To_Px (Px (1.0), Self.Content_Scale));
   begin
      if Content.Width <= 0.0 then
         return (Width => 1024.0, Height => 768.0, Ratio => Float (One_Px));
      end if;
      return (Width  => Float (Content.Width / One_Px),
              Height => Float (Content.Height / One_Px),
              Ratio  => Float (One_Px));
   end Media_Viewport;

   --  The default sheet, then CSS_Text: Combined. Page-sized text is
   --  passed by reference or built on the heap, never copied onto the
   --  stack.
   procedure Load_Sheets
     (Self     : in out Html_View;
      CSS_Text : String;
      Combined : String);

   procedure Load_Combined_CSS
     (Self     : in out Html_View;
      CSS_Text : String) is
   begin
      if Length (Self.Default_Closed) = 0 then
         Load_Sheets (Self, CSS_Text, CSS_Text);
      else
         declare
            Combined : Unbounded_String := Self.Default_Closed;
         begin
            Append (Combined, ASCII.LF);
            Append (Combined, CSS_Text);
            Load_Sheets (Self, CSS_Text, To_String (Combined));
         end;
      end if;
   end Load_Combined_CSS;

   --  W packed above a rule's index, so that sorting the keys sorts by
   --  specificity, then by the order written.
   function Order_Of (W : Adi.HTML_Selectors.Specificity) return Interfaces.Unsigned_64 is
      subtype Key is Interfaces.Unsigned_64;
      use type Key;
      Top : constant := 2 ** Order_Bits - 1;
   begin
      return
        ((Key (Natural'Min (W.Ids, Top)) * 2 ** Order_Bits
          + Key (Natural'Min (W.Classes, Top))) * 2 ** Order_Bits
         + Key (Natural'Min (W.Types, Top))) * 2 ** Order_Shift;
   end Order_Of;

   procedure Load_Sheets
     (Self     : in out Html_View;
      CSS_Text : String;
      Combined : String)
   is
      Started : constant Adi.Clock.Time := Adi.Clock.Now;
      Success : Boolean := True;
      View : constant Adi.CSS_Media.Viewport := Media_Viewport (Self);
      Default_Count : Natural := 0;
      --  Each selector as written, by the first rule naming it.
      Firsts : Selector_Firsts.Map;
   begin
      --  Anything that rebuilds the document invalidates a layout of
      --  the previous one.
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Doc.Document_CSS := To_Unbounded_String (CSS_Text);
      Self.Doc.Media_Queries := Adi.CSS_Media.Queries (Combined);
      Self.Doc.Media_Answers :=
        To_Unbounded_String (Adi.CSS_Media.Answers (Self.Doc.Media_Queries, View));
      --  A document's CSS is written for browsers, and what Adi does not
      --  read of it is no fault to log.
      Adi.CSS_Parser.Load_Rules
        (Self.Doc.CSS_Sheet, Adi.CSS_Media.Apply (Combined, View), Success,
         Report => False, Quirks => Self.Doc.Mode = Quirks);
      Self.Doc.Sheet_Rules.Clear;
      Clear (Self.Doc.Sheet_Slots);
      Self.Doc.Dynamic_Rules := False;
      Self.Doc.Has_Pseudo_Rules := False;
      Self.Doc.Element_Index := (others => <>);
      Self.Doc.Pseudo_Index := (others => <>);
      Self.Doc.Initial_Customs := Adi.CSS_Parser.Initial_Values (Self.Doc.CSS_Sheet);
      Self.Doc.Declaration_Cache.Clear;
      Clear (Self.Doc.Declaration_Slots);
      Self.Doc.Declaration_Bytes := 0;
      Drop_Cascades (Self);
      Self.Doc.Default_Rule_Last := 0;
      --  The default sheet leads Combined, closed: its rules are the
      --  first Default_Count written, counted again only when its text
      --  or its media queries' answers change.
      if Length (Self.Default_Closed) > 0 then
         declare
            Answers : constant String := Adi.CSS_Media.Answers (Self.Default_Queries, View);
         begin
            if not Self.Default_Counted or else Self.Default_Answers /= Answers then
               declare
                  Default_Sheet : Adi.CSS_Parser.Rule_Sheet;
                  Default_Ok    : Boolean;
               begin
                  Adi.CSS_Parser.Load_Rules
                    (Default_Sheet,
                     Adi.CSS_Media.Apply (To_String (Self.Default_Closed), View),
                     Default_Ok, Report => False, Quirks => Self.Doc.Mode = Quirks);
                  Self.Default_Count := Adi.CSS_Parser.Written_Count (Default_Sheet);
                  Self.Default_Answers := To_Unbounded_String (Answers);
                  Self.Default_Counted := True;
               end;
            end if;
            Default_Count := Self.Default_Count;
         end;
      end if;
      Self.Doc.Rule_Filters.Clear;
      Self.Doc.Match_Memos.Clear;
      Self.Doc.Match_Stamp := 0;
      for I in 1 .. Adi.CSS_Parser.Written_Count (Self.Doc.CSS_Sheet) loop
         if I = Default_Count + 1 then
            Self.Doc.Default_Rule_Last := Natural (Self.Doc.Sheet_Rules.Length);
         end if;
         declare
            Sel  : Adi.HTML_Selectors.Selector;
            Span : Rule_Span;
         begin
            if Adi.HTML_Selectors.Parse
                 (Adi.CSS_Parser.Written_Selector (Self.Doc.CSS_Sheet, I), Sel)
            then
               declare
                  Written : constant Rule_Slots := Adi.CSS_Parser.Written_Slots (Self.Doc.CSS_Sheet, I);
               begin
                  --  Its placement lines interned where it is read, which
                  --  fixes their set's place in the store.
                  Intern_Lines (Written);
                  Add (Self.Doc.Sheet_Slots, Written, Span);
               end;
               Self.Doc.Sheet_Rules.Append
                 (Sheet_Rule'(Selector => Sel,
                   Tag      => To_Unbounded_String (Adi.HTML_Selectors.Subject_Tag (Sel)),
                   Id       => To_Unbounded_String (Adi.HTML_Selectors.Subject_Id (Sel)),
                   Weight   => Adi.HTML_Selectors.Specificity_Of (Sel),
                   Rules    => Span,
                   Important => Adi.CSS_Parser.Written_Important (Self.Doc.CSS_Sheet, I),
                   Pseudo   => Adi.HTML_Selectors.Pseudo_Of (Sel),
                   Customs  => Adi.CSS_Parser.Written_Customs (Self.Doc.CSS_Sheet, I),
                   Pending  => Adi.CSS_Parser.Written_Pending (Self.Doc.CSS_Sheet, I)));
               Self.Doc.Rule_Filters.Append
                 (Rule_Filter'(Ancestors  => [others => 0],
                               First_Same => Self.Doc.Sheet_Rules.Last_Index,
                               Order      => Order_Of (Adi.HTML_Selectors.Specificity_Of (Sel))));
               Self.Doc.Match_Memos.Append (Match_Memo'(others => <>));
               declare
                  Text  : constant String :=
                    Adi.CSS_Parser.Written_Selector (Self.Doc.CSS_Sheet, I);
                  First : constant Selector_Firsts.Cursor := Firsts.Find (Text);
               begin
                  if Selector_Firsts.Has_Element (First) then
                     Self.Doc.Rule_Filters.Reference (Self.Doc.Rule_Filters.Last_Index).First_Same :=
                       Selector_Firsts.Element (First);
                  else
                     Firsts.Insert (Text, Self.Doc.Sheet_Rules.Last_Index);
                  end if;
               end;
               Self.Doc.Has_Pseudo_Rules :=
                 Self.Doc.Has_Pseudo_Rules
                 or else Adi.HTML_Selectors."/="
                           (Adi.HTML_Selectors.Pseudo_Of (Sel), Adi.HTML_Selectors.No_Pseudo);
               Self.Doc.Dynamic_Rules :=
                 Self.Doc.Dynamic_Rules or else Adi.HTML_Selectors.Is_Dynamic (Sel);
               declare
                  Index : constant Positive := Positive (Self.Doc.Sheet_Rules.Last_Index);

                  procedure File (Map : in out Rule_Buckets.Map; Key : String) is
                     Position : constant Rule_Buckets.Cursor := Map.Find (Key);
                  begin
                     if Rule_Buckets.Has_Element (Position) then
                        Map.Reference (Position).Append (Index);
                     else
                        Map.Insert (Key, Rule_Index_Vectors.To_Vector (Index, 1));
                     end if;
                  end File;

                  Id    : constant String := Adi.HTML_Selectors.Subject_Id (Sel);
                  Class : constant String := Adi.HTML_Selectors.Subject_Class (Sel);
                  Tag   : constant String := Adi.HTML_Selectors.Subject_Tag (Sel);
                  Attr  : constant String := Adi.HTML_Selectors.Subject_Attribute (Sel);

                  procedure Note (Kind : Adi.HTML_Selectors.Name_Kind; Name : String) is
                  begin
                     Mark (Self.Doc.Rule_Filters.Reference (Index).Ancestors, Ancestor_Key (Kind, Name));
                  end Note;

                  procedure File_In (Into : in out Rule_Index) is
                  begin
                     if Id /= "" then
                        File (Into.By_Id, Id);
                     elsif Class /= "" then
                        File (Into.By_Class, Class);
                     elsif Tag /= "" then
                        File (Into.By_Tag, Tag);
                     elsif Attr /= "" then
                        File (Into.By_Attribute, Attr);
                     else
                        Into.Any.Append (Index);
                     end if;
                  end File_In;
               begin
                  Adi.HTML_Selectors.Each_Ancestor_Name (Sel, Note'Access);
                  if Adi.HTML_Selectors."=" (Adi.HTML_Selectors.Pseudo_Of (Sel),
                                             Adi.HTML_Selectors.No_Pseudo)
                  then
                     File_In (Self.Doc.Element_Index);
                  else
                     File_In (Self.Doc.Pseudo_Index);
                  end if;
               end;
            end if;
         end;
      end loop;

      if Adi.CSS_Parser.Written_Count (Self.Doc.CSS_Sheet) <= Default_Count then
         Self.Doc.Default_Rule_Last := Natural (Self.Doc.Sheet_Rules.Length);
      end if;

      Self.Stats.Style_Time := Since (Started);
      Self.Stats.Cascade_Work := Self.Doc.Cascade_Work;
      Self.Stats.Cascade_Cut := Self.Doc.Cascade_Cut;
      Self.Stats.Sheet_Rules := Natural (Self.Doc.Sheet_Rules.Length);
      Self.Stats.Dropped_Rules := Adi.CSS_Parser.Dropped_Rules (Self.Doc.CSS_Sheet);

      if not Success then
         Adi.Log.Error
           ("Html_View CSS parse failed: " &
            Adi.CSS_Parser.Last_Error (Self.Doc.CSS_Sheet));
      end if;

      --  rem is of the html element's font-size, which the rules matching
      --  it (:root among them) decide.
      declare
         Html    : constant Positive := Natural (Self.Doc.Nodes.Length) + 1;
         Hits    : constant Rule_Index_Vectors.Vector :=
           Matching_Rules (Self, Html, Self.Doc.Element_Index);
         No_Hits : Rule_Index_Vectors.Vector;
         Customs : constant Natural := Custom_Set_Of (Self, 0, Hits, No_Hits, (others => <>));
         Values  : Adi.CSS_Parser.Custom_Property_Maps.Map renames
           Values_Ref (Self, Customs).Element.all;
         Root    : Rule_Slots;
      begin
         Merge_Matched (Self, Root, Hits, False, Values);
         Merge_Matched (Self, Root, Hits, True, Values);
         Intern_Lines (Root);
         Self.Doc.Root_Font_Size :=
           (if State_Of (Root, Prop_Font_Size) = Valued
            then Length_Of (Value_Of (Root, Prop_Font_Size))
            else Default_Font_Size);
      end;
      Reset_Custom_Sets (Self);
   end Load_Sheets;

   function Sized_Query (Media : String) return Boolean is
      L : constant String := Ada.Characters.Handling.To_Lower (Media);
   begin
      return Ada.Strings.Fixed.Index (L, "width") > 0
        or else Ada.Strings.Fixed.Index (L, "height") > 0
        or else Ada.Strings.Fixed.Index (L, "aspect") > 0
        or else Ada.Strings.Fixed.Index (L, "orientation") > 0;
   end Sized_Query;

end Adi.Widget.Html_View.Sheets;
