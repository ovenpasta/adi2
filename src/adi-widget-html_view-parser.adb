--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings;
with Ada.Strings.Fixed;
with Adi.CSS_Imports;
with Adi.Log;
with Adi.Widget.Html_View.Bidi_Prep;   use Adi.Widget.Html_View.Bidi_Prep;
with Adi.Widget.Html_View.Customs;     use Adi.Widget.Html_View.Customs;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Sheets;      use Adi.Widget.Html_View.Sheets;

package body Adi.Widget.Html_View.Parser is

   package Fix renames Ada.Strings.Fixed;

   procedure Append_Child
     (Self         : in out Html_View;
      Parent_Index : Positive;
      Child_Index  : Positive)
   is
      Position : Natural;
   begin
      --  In place: a copy of the parent would copy all its children.
      declare
         Parent_Node : Node renames Self.Nodes.Reference (Parent_Index).Element.all;
      begin
         if Parent_Node.Kind /= Element_Node then
            return;
         end if;
         Parent_Node.Children.Append (Natural (Child_Index));
         Position := Parent_Node.Children.Last_Index;
      end;
      Self.Nodes (Child_Index).Position := Position;
   end Append_Child;

   function Append_Element_Node
     (Self   : in out Html_View;
      Parent : Natural;
      Tag    : String;
      Attrs  : Element_Attributes) return Positive
   is
      Idx : Positive;
   begin
      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind     => Element_Node,
              Parent   => Parent,
              Position => 0,
              Generated => False,
              Tag_Name => To_Unbounded_String (Lower (Tag)),
              Attrs    => Attrs,
              Children => <>));

      Idx := Positive (Self.Nodes.Last_Index);

      if Parent > 0 then
         Append_Child (Self, Positive (Parent), Idx);
      end if;

      return Idx;
   end Append_Element_Node;

   procedure Append_Text_Node
     (Self         : in out Html_View;
      Parent_Index : Positive;
      S            : String)
   is
      Decoded : constant String := Decode_Entities (S);
      Idx     : Positive;
   begin
      if Decoded'Length = 0 or else Natural (Self.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;

      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind   => Text_Node,
              Parent => Natural (Parent_Index),
              Position => 0,
              Generated => False,
              Text   => To_Unbounded_String (Decoded)));
      Idx := Positive (Self.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Text_Node;

   procedure Append_Break_Node
     (Self         : in out Html_View;
      Parent_Index : Positive)
   is
      Idx : Positive;
   begin
      if Natural (Self.Nodes.Length) >= Max_Document_Nodes then
         return;
      end if;
      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind   => Break_Node,
              Parent => Natural (Parent_Index),
              Position => 0, Generated => False));
      Idx := Positive (Self.Nodes.Last_Index);
      Append_Child (Self, Parent_Index, Idx);
   end Append_Break_Node;

   --  The document's details elements, open or not, each with the
   --  summary it shows: its first summary child, else one made for it
   --  holding "Details", as its first child, while the document has room
   --  for it.
   procedure Find_Details (Self : in out Html_View) is
      Last : constant Natural := Natural (Self.Nodes.Length);
   begin
      Self.Details.Clear;
      for E in 1 .. Last loop
         if Self.Nodes (E).Kind = Element_Node and then Self.Nodes (E).Tag_Name = "details" then
            declare
               Found  : Boolean;
               Unused : constant String :=
                 Find_Attribute (To_String (Self.Nodes (E).Attrs.Raw_Attrs), "open", Found);
               pragma Unreferenced (Unused);
               State  : Details_State := (Open => Found, Written_Open => Found, Summary => 0);
            begin
               for K in 1 .. Natural (Self.Nodes (E).Children.Length) loop
                  declare
                     C : constant Natural := Self.Nodes (E).Children (K);
                  begin
                     if C > 0 and then Self.Nodes (C).Kind = Element_Node
                       and then Self.Nodes (C).Tag_Name = "summary"
                     then
                        State.Summary := C;
                        exit;
                     end if;
                  end;
               end loop;
               if State.Summary = 0
                 and then Natural (Self.Nodes.Length) + 2 <= Max_Document_Nodes
               then
                  Self.Nodes.Append
                    (Node'(Kind      => Element_Node,
                           Parent    => E,
                           Position  => 1,
                           Generated => False,
                           Tag_Name  => To_Unbounded_String ("summary"),
                           Attrs     => <>,
                           Children  => <>));
                  State.Summary := Positive (Self.Nodes.Last_Index);
                  Self.Nodes.Append
                    (Node'(Kind      => Text_Node,
                           Parent    => State.Summary,
                           Position  => 1,
                           Generated => False,
                           Text      => To_Unbounded_String ("Details")));
                  Self.Nodes.Reference (State.Summary).Children.Append
                    (Positive (Self.Nodes.Last_Index));
                  declare
                     Kids : Node_Index_Vectors.Vector := Self.Nodes (E).Children;
                  begin
                     Kids.Prepend (State.Summary);
                     for K in 2 .. Kids.Last_Index loop
                        if Kids (K) > 0 then
                           Self.Nodes.Reference (Kids (K)).Position := K;
                        end if;
                     end loop;
                     Self.Nodes.Reference (E).Children := Kids;
                  end;
               end if;
               Self.Details.Insert (E, State);
            end;
         end if;
      end loop;
   end Find_Details;

   procedure Parse_HTML (Self : in out Html_View; Source : String) is
      Stack      : Node_Index_Vectors.Vector;
      package Name_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);
      --  Elements past Max_Depth, not opened but waiting for their end.
      Unopened   : Name_Vectors.Vector;
      CSS_Buffer : Unbounded_String := Null_Unbounded_String;
      --  What the document's imports have spent of their limits.
      Imports    : Adi.CSS_Imports.Budget;

      --  An imported sheet, unless its media cannot match with any view
      --  size: as for a link.
      function Fetch_Import (Reference, Media : String) return String is
        (if Media = "" or else Sized_Query (Media)
            or else Adi.CSS_Media.Matches (Media, Media_Viewport (Self))
         then Load_Text_Resource (Self, Reference)
         else "");

      --  A sheet named by Base ("" for one in the document), under the
      --  media query list Media, its imports followed.
      procedure Append_Sheet (Sheet, Base, Media : String) is
      begin
         if Sheet'Length = 0 then
            return;
         end if;
         if Media /= "" then
            Append (CSS_Buffer, "@media ");
            Append (CSS_Buffer, Media);
            Append (CSS_Buffer, " {");
         end if;
         Adi.CSS_Imports.Expand
           (Sheet, Base, Fetch_Import'Access, Imports, CSS_Buffer);
         if Media /= "" then
            Append (CSS_Buffer, ASCII.LF);
            Append (CSS_Buffer, '}');
         end if;
         Append (CSS_Buffer, ASCII.LF);
      end Append_Sheet;

      function Current_Parent return Positive is
      begin
         return Positive (Stack.Element (Positive (Stack.Last_Index)));
      end Current_Parent;

      --  The document holds Max_Document_Nodes: nothing more is read.
      function Full return Boolean is
        (Natural (Self.Nodes.Length) >= Max_Document_Nodes);

      --  Elements open, and left unopened, whose content HTML keeps
      --  inert (template) or reads as text (textarea, xmp, iframe,
      --  noembed, noframes, plaintext): counted as they open and close,
      --  so a meta asks in constant time.
      Inert_Open, Inert_Unopened : Natural := 0;

      function Inert (Tag : Unbounded_String) return Boolean is
        (Tag = "template" or else Tag = "textarea" or else Tag = "xmp"
         or else Tag = "iframe" or else Tag = "noembed" or else Tag = "noframes"
         or else Tag = "plaintext");

      function Inside_Inert return Boolean is (Inert_Open + Inert_Unopened > 0);

      procedure Push (Idx : Positive) is
      begin
         Stack.Append (New_Item => Natural (Idx));
         if Inert (Self.Nodes (Idx).Tag_Name) then
            Inert_Open := Inert_Open + 1;
         end if;
      end Push;

      procedure Pop is
      begin
         if Inert (Self.Nodes (Positive (Stack.Last_Element)).Tag_Name) then
            Inert_Open := Inert_Open - 1;
         end if;
         Stack.Delete_Last;
      end Pop;

      procedure Push_Unopened (Name : Unbounded_String) is
      begin
         Unopened.Append (Name);
         if Inert (Name) then
            Inert_Unopened := Inert_Unopened + 1;
         end if;
      end Push_Unopened;

      procedure Pop_Unopened is
      begin
         if Inert (Unopened.Last_Element) then
            Inert_Unopened := Inert_Unopened - 1;
         end if;
         Unopened.Delete_Last;
      end Pop_Unopened;

      --  The innermost element named Name left unopened, or 0.
      function Unopened_Index (Name : String) return Natural is
      begin
         for U in reverse 1 .. Natural (Unopened.Length) loop
            if To_String (Unopened (U)) = Name then
               return U;
            end if;
         end loop;
         return 0;
      end Unopened_Index;
   begin
      --  Anything that rebuilds the document invalidates a layout of
      --  the previous one.
      Self.Doc_Generation := Self.Doc_Generation + 1;
      Self.Nodes.Clear;
      Self.Pseudo_Nodes.Clear;
      Self.Cascades.Clear;
      Self.Generated_Current := False;
      Reset_Custom_Sets (Self);
      Self.Hovered_Node := 0;
      Self.Active_Node := 0;
      Self.Pressed_Summary := 0;
      Self.Details.Clear;
      --  An empty source is no document, in no quirks, as after Clear.
      Self.Mode :=
        (if Self.Quirks_Detection and then Source'Length > 0 then Document_Mode_Of (Source)
         else No_Quirks);
      Self.Has_Cell_Hints := False;
      Self.Refresh := Adi.HTML_Refresh.No_Refresh;
      Self.Body_Element := 0;
      Self.Link_Color := Opt_Text_Color.Unset;
      Self.Table_Hints.Clear;
      Self.Directions.Clear;
      Self.Bidi_Text := False;
      Self.Bidi_Dir := False;
      Self.Bidi_RTL_Seen := False;

      Self.Nodes.Append
        (New_Item =>
           Node'
             (Kind     => Element_Node,
              Parent   => 0,
              Position => 0,
              Generated => False,
              Tag_Name => To_Unbounded_String ("__root__"),
              Attrs    => (others => Null_Unbounded_String),
              Children => <>));
      Stack.Append (New_Item => 1);

      if Source'Length = 0 then
         Load_Combined_CSS (Self, "");
         return;
      end if;

      declare
         I            : Positive := Source'First;
         Text_Start   : Positive := Source'First;
         Lower_Source : constant String := Lower (Source);

         procedure Flush_Text (Stop_At : Natural) is
         begin
            if Stop_At >= Text_Start and then Text_Start <= Source'Last then
               Append_Text_Node (Self, Current_Parent, Source (Text_Start .. Stop_At));
            end if;
         end Flush_Text;

         function Find_Inline_SVG_Close_End
           (Start_After_Open_Tag : Positive) return Natural
         is
            Pos   : Integer := Start_After_Open_Tag;
            Depth : Natural := 1;
         begin
            while Pos <= Source'Last loop
               declare
                  L : constant Natural := Fix.Index (Source, "<", From => Pos);
               begin
                  exit when L = 0;

                  if L + 3 <= Source'Last and then Source (L + 1 .. L + 3) = "!--" then
                     declare
                        Comment_End : constant Natural := Fix.Index (Source, "-->", From => L + 4);
                     begin
                        exit when Comment_End = 0;
                        Pos := Integer (Comment_End) + 3;
                     end;
                  else
                     declare
                        Tag_End : Natural := Find_Tag_End (Source, L + 1);
                     begin
                        if Tag_End = 0 then
                           Tag_End := Fix.Index (Source, ">", From => L + 1);
                        end if;
                        exit when Tag_End = 0;

                        declare
                           Raw_Tag  : String renames Source (L + 1 .. Tag_End - 1);
                           Tag_Name : constant String := Extract_Tag_Name (Raw_Tag);
                        begin
                           if Tag_Name = "svg" then
                              if Is_Closing_Tag (Raw_Tag) then
                                 if Depth = 1 then
                                    return Tag_End;
                                 end if;
                                 Depth := Depth - 1;
                              elsif not Is_Self_Closing (Raw_Tag, Tag_Name) then
                                 Depth := Depth + 1;
                              end if;
                           end if;
                        end;

                        Pos := Integer (Tag_End) + 1;
                     end;
                  end if;
               end;
            end loop;

            return 0;
         end Find_Inline_SVG_Close_End;
      begin
         while I <= Source'Last loop
            exit when Full;
            if Source (I) /= '<' then
               I := I + 1;
            else
               if I > Text_Start then
                  Flush_Text (I - 1);
               end if;

               if I + 3 <= Source'Last and then Source (I + 1 .. I + 3) = "!--" then
                  declare
                     Comment_End : constant Natural := Fix.Index (Source, "-->", From => I + 4);
                  begin
                     if Comment_End = 0 then
                        exit;
                     end if;

                     I := Comment_End + 3;
                     Text_Start := I;
                  end;
               else
                  declare
                     --  A declaration or processing instruction ends at
                     --  its first >, quotes or not, as a bogus comment.
                     End_Pos : Natural :=
                       (if I + 1 <= Source'Last and then Source (I + 1) in '!' | '?'
                        then Fix.Index (Source, ">", From => I + 1)
                        else Find_Tag_End (Source, I + 1));
                  begin
                     if End_Pos = 0 then
                        End_Pos := Fix.Index (Source, ">", From => I + 1);
                     end if;

                     if End_Pos = 0 then
                        Append_Text_Node (Self, Current_Parent, Source (I .. Source'Last));
                        exit;
                     elsif End_Pos <= I + 1 then
                        I := End_Pos + 1;
                        Text_Start := I;
                     else
                        declare
                           Raw_Tag      : String renames Source (I + 1 .. End_Pos - 1);
                           Name         : constant String := Extract_Tag_Name (Raw_Tag);
                           Closing      : constant Boolean := Is_Closing_Tag (Raw_Tag);
                           Consumed_Tag : Boolean := False;
                        begin
                           if Name'Length = 0 then
                              Append_Text_Node (Self, Current_Parent, Source (I .. End_Pos));

                           --  A declaration (a doctype) or a processing
                           --  instruction is no element.
                           elsif Name (Name'First) = '!' or else Name (Name'First) = '?' then
                              null;

                           elsif Name = "style" and then not Closing then
                              declare
                                 Close_Pos : constant Natural :=
                                   Fix.Index (Lower_Source, "</style>", From => End_Pos + 1);
                              begin
                                 if Close_Pos = 0 then
                                    if End_Pos + 1 <= Source'Last then
                                       Append_Sheet (Source (End_Pos + 1 .. Source'Last), "", "");
                                    end if;
                                    exit;
                                 end if;

                                 if Close_Pos > End_Pos + 1 then
                                    Append_Sheet (Source (End_Pos + 1 .. Close_Pos - 1), "", "");
                                 end if;

                                 I := Close_Pos + 8;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           --  A script's text is code and a title's is not
                           --  page content: neither is parsed or shown.
                           elsif (Name = "script" or else Name = "title")
                             and then not Closing
                           then
                              declare
                                 Close_Pos : constant Natural :=
                                   Fix.Index (Lower_Source, "</" & Name, From => End_Pos + 1);
                                 Gt : constant Natural :=
                                   (if Close_Pos = 0 then 0
                                    else Fix.Index (Source, ">", From => Close_Pos));
                              begin
                                 --  Unclosed: the rest of the source is its text.
                                 if Close_Pos = 0 or else Gt = 0 then
                                    Text_Start := Source'Last + 1;
                                    exit;
                                 end if;
                                 I := Gt + 1;
                                 Text_Start := I;
                                 Consumed_Tag := True;
                              end;

                           elsif Name = "link" and then not Closing then
                              declare
                                 Rel   : constant String := Lower (Extract_Attribute (Raw_Tag, "rel"));
                                 Href  : constant String := Extract_Attribute (Raw_Tag, "href");
                                 Media : constant String := Extract_Attribute (Raw_Tag, "media");
                              begin
                                 --  A sheet whose media cannot depend on the
                                 --  view's size, and does not match, print
                                 --  most often, is not fetched, nor one whose
                                 --  media could break out of the block that
                                 --  wraps it. The rest stay under their
                                 --  query, for a resize to answer again.
                                 if Rel = "stylesheet" and then Href'Length > 0
                                   and then Adi.CSS_Imports.Plain_Media (Media)
                                   and then (Media = ""
                                             or else Sized_Query (Media)
                                             or else Adi.CSS_Media.Matches
                                                       (Media, Media_Viewport (Self)))
                                 then
                                    declare
                                       CSS_Text : constant String := Load_Text_Resource (Self, Href);
                                    begin
                                       if CSS_Text'Length > 0 then
                                          Append_Sheet (CSS_Text, Href, Media);
                                       else
                                          Adi.Log.Debug ("Html_View: stylesheet not available yet: "
                                                         & Href (Href'First .. Natural'Min (Href'Last, Href'First + 79)));
                                       end if;
                                    end;
                                 end if;
                              end;

                           elsif Name = "br" and then not Closing then
                              Append_Break_Node (Self, Current_Parent);

                           elsif Name = "svg" and then not Closing then
                              declare
                                 Attrs : Element_Attributes :=
                                   (Id_Attr    => To_Unbounded_String (Extract_Attribute (Raw_Tag, "id")),
                                    Class_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "class")),
                                    Style_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "style")),
                                    Href_Attr  => To_Unbounded_String (Extract_Attribute (Raw_Tag, "href")),
                                    Src_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "src")),
                                    Alt_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "alt")),
                                    Value_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "value")),
                                    Start_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "start")),
                                    Width_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "width")),
                                    Height_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "height")),
                                    Svg_Source_Attr => Null_Unbounded_String,
                                    Raw_Attrs  => To_Unbounded_String (Attribute_Text (Raw_Tag)));
                                 Svg_End : Natural := 0;
                                 begin
                                 if Full then
                                    null;
                                 elsif Is_Self_Closing (Raw_Tag, Name) then
                                    declare
                                       Empty_Svg : constant String :=
                                         "<svg xmlns=""http://www.w3.org/2000/svg""></svg>";
                                       Unused_Node_Idx : Positive;
                                    begin
                                       Attrs.Svg_Source_Attr := To_Unbounded_String (Empty_Svg);
                                       Unused_Node_Idx :=
                                         Append_Element_Node
                                         (Self,
                                          Parent => Natural (Current_Parent),
                                          Tag    => Name,
                                          Attrs  => Attrs);
                                       pragma Unreferenced (Unused_Node_Idx);
                                    end;
                                 else
                                    Svg_End := Find_Inline_SVG_Close_End (End_Pos + 1);
                                    if Svg_End > End_Pos then
                                       declare
                                          Unused_Node_Idx : Positive;
                                       begin
                                       Attrs.Svg_Source_Attr := To_Unbounded_String (Source (I .. Svg_End));
                                       Unused_Node_Idx :=
                                         Append_Element_Node
                                         (Self,
                                          Parent => Natural (Current_Parent),
                                          Tag    => Name,
                                          Attrs  => Attrs);
                                       pragma Unreferenced (Unused_Node_Idx);
                                       end;
                                       I := Svg_End + 1;
                                       Text_Start := I;
                                       Consumed_Tag := True;
                                    else
                                       Append_Text_Node (Self, Current_Parent, Source (I .. End_Pos));
                                    end if;
                                 end if;
                              end;

                           --  The closing tag of an element left unopened past
                           --  Max_Depth closes it, and those left unopened
                           --  inside it, but nothing that is open.
                           elsif Closing and then Unopened_Index (Name) > 0 then
                              declare
                                 Match : constant Positive := Unopened_Index (Name);
                              begin
                                 while Natural (Unopened.Length) >= Match loop
                                    Pop_Unopened;
                                 end loop;
                              end;

                           elsif Closing then
                              declare
                                 Match_Pos : Natural := 0;
                              begin
                                 for S_Pos in reverse 1 .. Natural (Stack.Length) loop
                                    declare
                                       --  Read in place: a copy of the node would
                                       --  copy its children too.
                                       Candidate_Idx : constant Positive :=
                                         Positive (Stack.Element (Positive (S_Pos)));
                                    begin
                                       if Self.Nodes (Candidate_Idx).Kind = Element_Node
                                         and then To_String (Self.Nodes (Candidate_Idx).Tag_Name) = Name
                                       then
                                          Match_Pos := S_Pos;
                                          exit;
                                       end if;
                                    end;
                                 end loop;

                                 if Match_Pos > 1 then
                                    while Natural (Stack.Length) >= Match_Pos loop
                                       Pop;
                                    end loop;
                                    --  What was left unopened sat inside them.
                                    Unopened.Clear;
                                    Inert_Unopened := 0;
                                 end if;
                              end;

                           else
                              --  Implied close: a start tag closes the open element
                              --  it cannot sit in, within its scope: an li the
                              --  open li in its list, a cell the open cell in its
                              --  row, a row the open row in its table section, a
                              --  section the open section in its table.
                              --  Inside elements left unopened, it closes
                              --  among them alone.
                              if Implied_Scope (Name) /= "" and then not Unopened.Is_Empty then
                                 for U in reverse 1 .. Natural (Unopened.Length) loop
                                    declare
                                       T : constant String := To_String (Unopened (U));
                                    begin
                                       if Closed_By (Name, T) then
                                          while Natural (Unopened.Length) >= U loop
                                             Pop_Unopened;
                                          end loop;
                                          exit;
                                       end if;
                                       exit when Ada.Strings.Fixed.Index
                                                   (Implied_Scope (Name), " " & T & " ") > 0;
                                    end;
                                 end loop;

                              elsif Implied_Scope (Name) /= "" then
                                 declare
                                    Implied_Pos : Natural := 0;
                                 begin
                                    for S_Pos in reverse 1 .. Natural (Stack.Length) loop
                                       declare
                                          Candidate_Idx : constant Positive :=
                                            Positive (Stack.Element (Positive (S_Pos)));
                                       begin
                                          if Self.Nodes (Candidate_Idx).Kind = Element_Node then
                                             declare
                                                T : constant String :=
                                                  To_String (Self.Nodes (Candidate_Idx).Tag_Name);
                                             begin
                                                if Closed_By (Name, T) then
                                                   Implied_Pos := S_Pos;
                                                   exit;
                                                elsif Ada.Strings.Fixed.Index
                                                        (Implied_Scope (Name), " " & T & " ") > 0
                                                then
                                                   exit;
                                                end if;
                                             end;
                                          end if;
                                       end;
                                    end loop;

                                    if Implied_Pos > 0 then
                                       while Natural (Stack.Length) >= Implied_Pos loop
                                          Pop;
                                       end loop;
                                    end if;
                                 end;
                              end if;

                              --  The first refresh whose content parses
                              --  is the document's, but for one in
                              --  inert content or what HTML reads as
                              --  text.
                              if Name = "meta" and then not Self.Refresh.Present
                                and then Adi.HTML_Refresh.Is_Refresh
                                           (Extract_Attribute (Raw_Tag, "http-equiv"))
                                and then not Inside_Inert
                              then
                                 Self.Refresh :=
                                   Adi.HTML_Refresh.Parse (Extract_Attribute (Raw_Tag, "content"));
                              end if;

                              declare
                                 Attrs : constant Element_Attributes :=
                                   (Id_Attr    => To_Unbounded_String (Extract_Attribute (Raw_Tag, "id")),
                                    Class_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "class")),
                                    Style_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "style")),
                                    Href_Attr  => To_Unbounded_String (Extract_Attribute (Raw_Tag, "href")),
                                    Src_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "src")),
                                    Alt_Attr   => To_Unbounded_String (Extract_Attribute (Raw_Tag, "alt")),
                                    Value_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "value")),
                                    Start_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "start")),
                                    Width_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "width")),
                                    Height_Attr => To_Unbounded_String (Extract_Attribute (Raw_Tag, "height")),
                                    Svg_Source_Attr => Null_Unbounded_String,
                                    Raw_Attrs  => To_Unbounded_String (Attribute_Text (Raw_Tag)));
                                 New_Node_Idx : Positive;
                              begin
                                 --  Past Max_Depth an element is not opened;
                                 --  its text goes to the deepest one open.
                                 if Full then
                                    null;
                                 elsif Natural (Stack.Length) < Max_Depth then
                                    New_Node_Idx :=
                                      Append_Element_Node
                                        (Self,
                                         Parent => Natural (Current_Parent),
                                         Tag    => Name,
                                         Attrs  => Attrs);

                                    if not Is_Self_Closing (Raw_Tag, Name) then
                                       Push (New_Node_Idx);
                                    end if;
                                    if Name = "body" and then Self.Body_Element = 0 then
                                       Self.Body_Element := New_Node_Idx;
                                    elsif Name = "table" and then not Self.Has_Cell_Hints then
                                       declare
                                          Raw : constant String := To_String (Attrs.Raw_Attrs);
                                          Padded, Bordered : Boolean;
                                          Unused_P : constant String :=
                                            Find_Attribute (Raw, "cellpadding", Padded);
                                          Unused_B : constant String :=
                                            Find_Attribute (Raw, "border", Bordered);
                                          pragma Unreferenced (Unused_P, Unused_B);
                                       begin
                                          Self.Has_Cell_Hints := Padded or else Bordered;
                                       end;
                                    end if;
                                 elsif not Is_Self_Closing (Raw_Tag, Name) then
                                    Push_Unopened (To_Unbounded_String (Name));
                                 end if;
                              end;
                           end if;

                           if not Consumed_Tag then
                              I := End_Pos + 1;

                              --  HTML drops one newline right after the start
                              --  tag of pre, listing and textarea.
                              if not Closing
                                and then (Name = "pre" or else Name = "listing"
                                          or else Name = "textarea")
                                and then I <= Source'Last
                              then
                                 if Source (I) = ASCII.LF then
                                    I := I + 1;
                                 elsif Source (I) = ASCII.CR then
                                    I := I + 1;
                                    if I <= Source'Last and then Source (I) = ASCII.LF then
                                       I := I + 1;
                                    end if;
                                 end if;
                              end if;

                              Text_Start := I;
                           end if;
                        end;
                     end if;
                  end;
               end if;
            end if;
         end loop;

         if Text_Start <= Source'Last then
            Flush_Text (Source'Last);
         end if;
      end;

      --  The body's link attribute colours every link.
      if Self.Body_Element /= 0 then
         declare
            Found : Boolean;
            Text  : constant String :=
              Find_Attribute
                (To_String (Self.Nodes (Self.Body_Element).Attrs.Raw_Attrs), "link", Found);
            Col   : Color_Value;
         begin
            if Found and then Legacy_Color (Text, Col) then
               Self.Link_Color := Set (Col);
            end if;
         end;
      end if;

      Find_Details (Self);
      Note_Directions (Self);
      Load_Combined_CSS (Self, To_String (CSS_Buffer));
   end Parse_HTML;

   function Details_Of_Summary (Self : Html_View; Index : Positive) return Natural is
   begin
      if Self.Details.Is_Empty or else Index > Natural (Self.Nodes.Length) then
         return 0;
      end if;
      declare
         Parent   : constant Natural := Self.Nodes (Index).Parent;
         Position : constant Details_Maps.Cursor :=
           (if Parent = 0 then Details_Maps.No_Element else Self.Details.Find (Parent));
      begin
         return (if Details_Maps.Has_Element (Position)
                   and then Details_Maps.Element (Position).Summary = Index
                 then Parent else 0);
      end;
   end Details_Of_Summary;

end Adi.Widget.Html_View.Parser;
