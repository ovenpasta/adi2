--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Strings.Fixed;
with Ada.Unchecked_Conversion;
with Interfaces;
with Adi.CSS_Styles.Rule_Pools;
with Adi.Layout_Util;       use Adi.Layout_Util;
with Adi.Resolved_Styles;
with Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Replaced;
with Adi.Widget.Html_View.Work;
with Adi.Build_Profile;
with Adi.Value_Arenas;

package body Adi.Widget.Html_View.Testing is

   function Max_Alt_Text_Bytes return Natural is (Replaced.Max_Alt_Text_Bytes);

   function Layout_Pass_Count (H : Html_View_Handle) return Layout_Pass_Counter
   is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr = null then
         return 0;
      end if;
      return Layout_Pass_Counter (Html_View (Ptr.all).Layout_Passes);
   end Layout_Pass_Count;

   function View (H : Html_View_Handle) return access constant Html_View is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      return (if Ptr = null then null else Html_View (Ptr.all)'Access);
   end View;

   function Document_Item_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0
      else Natural (View (H).Doc.Layout_Cache.Items.Length));

   function Document_Item (H : Html_View_Handle; I : Positive) return Item is
     (View (H).Doc.Layout_Cache.Items.Element (I));

   function Line_Item (H : Html_View_Handle; I : Positive) return Item is
      V     : Html_View renames View (H).all;
      It    : Item := Get_Item (To_Widget_Handle (H), I);
      Style : Resolved_Style;
      Line  : Metrics.Line_Metrics;
   begin
      if It.Kind = Text_Item and then It.Has_Style_Override then
         --  Its font size has the scale in it.
         Style := Adi.Resolved_Styles.Ref (It.Style_Override).all;
         Style.Font_Size :=
           Pixels_As_Length (Length_To_Px (Style.Font_Size) / V.Content_Scale);
         Line :=
           Metrics.Measure_Line
             (Style, V.Content_Scale,
              Metrics.Html_Root_Font_Size_Px
                (V.Doc.Root_Font_Size, V.Content_Scale, V.Geometry.Width, V.Geometry.Height),
              V.Geometry.Width, V.Geometry.Height);
         It.Geometry.Y := It.Geometry.Y - (Line.Above - Line.Ascent);
         It.Geometry.Height := Line.Above + Line.Below;
      end if;
      return It;
   end Line_Item;

   procedure Select_Between (H : Html_View_Handle; First, Last : String) is
      Doc : Document_State renames
        Html_View (Resolve_Handle (To_Widget_Handle (H)).all).Doc.all;

      function Find (Needle : String; From : Positive) return Text_Position is
      begin
         for I in From .. Doc.Source_Nodes loop
            if Doc.Nodes (I).Kind = Text_Node and then Index (Doc.Nodes (I).Text, Needle) > 0 then
               return (I, Index (Doc.Nodes (I).Text, Needle));
            end if;
         end loop;
         return (others => <>);
      end Find;
   begin
      Doc.Selected.First := Find (First, 1);
      Doc.Selected.Last := Find (Last, Doc.Selected.First.Node);
      Doc.Selected.Last.Offset := Doc.Selected.Last.Offset + Last'Length;
   end Select_Between;

   function Document_Link_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0
      else Natural (View (H).Doc.Layout_Cache.Links.Length));

   function Document_Link_Geometry
     (H : Html_View_Handle; I : Positive) return Rectangle is
     (View (H).Doc.Layout_Cache.Links.Element (I).Geometry);

   function Document_Link_Href (H : Html_View_Handle; I : Positive) return String is
     (To_String (View (H).Doc.Layout_Cache.Links.Element (I).Href));

   function Custom_Set_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Doc.Custom_Sets.Length));

   function Largest_Custom_Set (H : Html_View_Handle) return Natural is
      Most : Natural := 0;
   begin
      if View (H) /= null then
         for Bytes of View (H).Doc.Custom_Set_Bytes loop
            Most := Natural'Max (Most, Bytes);
         end loop;
      end if;
      return Most;
   end Largest_Custom_Set;

   function Custom_Total_Bytes (H : Html_View_Handle) return Natural is
      Total : Natural := 0;
   begin
      if View (H) /= null then
         for Bytes of View (H).Doc.Custom_Set_Bytes loop
            Total := Total + Bytes;
         end loop;
      end if;
      return Total;
   end Custom_Total_Bytes;

   function Counted_Custom_Total (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Doc.Custom_Total);

   function Initial_Custom_Bytes (H : Html_View_Handle) return Natural is
     (if View (H) = null or else View (H).Doc.Custom_Set_Bytes.Is_Empty then 0
      else View (H).Doc.Custom_Set_Bytes.First_Element);

   function Largest_Custom_Set_Entries (H : Html_View_Handle) return Natural is
      Most : Natural := 0;
   begin
      if View (H) /= null then
         for Set of View (H).Doc.Custom_Sets loop
            Most := Natural'Max (Most, Natural (Set.Length));
         end loop;
      end if;
      return Most;
   end Largest_Custom_Set_Entries;

   function Image_Cache_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Doc.Image_Cache.Length));

   function Derived_Image_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Doc.Derived_Images);

   function Mask_Pixel_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Doc.Mask_Pixels);

   function Declaration_Cache_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Doc.Declaration_Cache.Length));

   function Element_Rules
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Style_Rules
   is
      V : constant access constant Html_View := View (H);
      E : Natural := 0;
   begin
      Found := False;
      if V = null or else V.Doc.Nodes.Is_Empty then
         return (others => <>);
      end if;
      if Id = "" then
         E := V.Doc.Body_Element;
      else
         for K in 1 .. Natural (V.Doc.Nodes.Length) loop
            if V.Doc.Nodes (K).Kind = Element_Node
              and then To_String (V.Doc.Nodes (K).Attrs.Id_Attr) = Id
            then
               E := K;
               exit;
            end if;
         end loop;
      end if;
      if E = 0 or else E > Natural (V.Doc.Cascades.Length) or else not V.Doc.Cascades (E).Valid then
         return (others => <>);
      end if;
      Found := True;
      return Rules_Of (Adi.CSS_Styles.Rule_Pools.Slots_Of (V.Doc.Cascade_Slots, V.Doc.Cascades (E).Rules));
   end Element_Rules;

   function Element_Style
     (H : Html_View_Handle; Id : String; Found : out Boolean)
      return Adi.CSS_Styles.Resolved_Style
   is
      V     : constant access constant Html_View := View (H);
      E     : Natural := 0;
      Chain : Node_Index_Vectors.Vector;
      Style : Adi.CSS_Styles.Resolved_Style;
   begin
      Found := False;
      if V = null then
         return Style;
      end if;
      if Id = "" then
         E := V.Doc.Body_Element;
      end if;
      for K in 1 .. (if Id = "" then 0 else Natural (V.Doc.Nodes.Length)) loop
         if V.Doc.Nodes (K).Kind = Element_Node
           and then To_String (V.Doc.Nodes (K).Attrs.Id_Attr) = Id
         then
            E := K;
            exit;
         end if;
      end loop;
      while E /= 0 loop
         if E > Natural (V.Doc.Cascades.Length) or else not V.Doc.Cascades (E).Valid then
            return Style;
         end if;
         Chain.Prepend (E);
         E := V.Doc.Nodes (E).Parent;
      end loop;
      if Chain.Is_Empty then
         return Style;
      end if;
      for K in Chain.First_Index .. Chain.Last_Index loop
         Style := Cascade.Resolve_Element_Style
           (V.all, Chain (K), Style, Has_Parent => K /= Chain.First_Index);
      end loop;
      Found := True;
      return Style;
   end Element_Style;

   function Document_Tree (H : Html_View_Handle; Whole : Boolean := False) return String is
      V      : constant access constant Html_View := View (H);
      Result : Unbounded_String;
      --  Nodes to visit, last first, with their depth.
      Todo, Depths : Node_Index_Vectors.Vector;
   begin
      if V = null or else V.Doc.Nodes.Is_Empty then
         return "";
      elsif Whole then
         Todo.Append (1);
         Depths.Append (0);
      elsif V.Doc.Body_Element /= 0 then
         for K in reverse 1 .. Natural (V.Doc.Nodes (V.Doc.Body_Element).Children.Length) loop
            Todo.Append (V.Doc.Nodes (V.Doc.Body_Element).Children (K));
            Depths.Append (0);
         end loop;
      end if;
      while not Todo.Is_Empty loop
         declare
            N     : constant Positive := Todo.Last_Element;
            Depth : constant Natural := Depths.Last_Element;
         begin
            Todo.Delete_Last;
            Depths.Delete_Last;
            if not V.Doc.Nodes (N).Generated then
               Append (Result, Depth * "  ");
               case V.Doc.Nodes (N).Kind is
                  when Element_Node =>
                     Append (Result, '<');
                     if V.Doc.Nodes (N).Namespace = SVG_Namespace then
                        Append (Result, "svg:");
                     end if;
                     Append (Result, V.Doc.Nodes (N).Tag_Name);
                     Append (Result, V.Doc.Nodes (N).Attrs.Raw_Attrs);
                     Append (Result, '>');
                  when Text_Node =>
                     Append (Result, '"');
                     Append (Result, V.Doc.Nodes (N).Text);
                     Append (Result, '"');
               end case;
               if V.Doc.Nodes (N).In_SVG then
                  Append (Result, " ^");
               end if;
               Append (Result, ASCII.LF);
               if V.Doc.Nodes (N).Kind = Element_Node then
                  for K in reverse 1 .. Natural (V.Doc.Nodes (N).Children.Length) loop
                     Todo.Append (V.Doc.Nodes (N).Children (K));
                     Depths.Append (Depth + 1);
                  end loop;
               end if;
            end if;
         end;
      end loop;
      return To_String (Result);
   end Document_Tree;

   function Html5lib_Tree (H : Html_View_Handle) return String is
      package Attribute_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, String);
      V      : constant access constant Html_View := View (H);
      Result : Unbounded_String;
      --  Nodes to visit, last first, with their level; and the level of
      --  the text the result ends in, -1 for none.
      Todo, Levels : Node_Index_Vectors.Vector;
      In_Text      : Integer := -1;

      procedure Add_Attributes (N : Positive; Level : Natural) is
         Raw   : constant String := To_String (V.Doc.Nodes (N).Attrs.Raw_Attrs);
         Found : Attribute_Maps.Map;

         procedure Take (Key : String; First : Positive; Last : Natural; Stop : out Boolean) is
            Colon : constant Natural := Ada.Strings.Fixed.Index (Key, ":");
            Name  : String :=
              (if V.Doc.Nodes (N).Namespace = SVG_Namespace then Markup.SVG_Attribute_Name (Key) else Key);
         begin
            Stop := False;
            if Colon > 0 and then V.Doc.Nodes (N).Namespace = SVG_Namespace
              and then Markup.Foreign_Attribute_Namespace (Key) in Markup.XLink_Namespace | Markup.XML_Namespace
            then
               Name (Colon) := ' ';
            end if;
            if not Found.Contains (Name) then
               Found.Insert (Name, Markup.Decode_Entities (Raw (First .. Last), In_Attribute => True));
            end if;
         end Take;
      begin
         Markup.Scan_Attributes (Raw, Take'Access);
         for Position in Found.Iterate loop
            Append (Result, "| " & Level * "  " & Attribute_Maps.Key (Position) & "=""");
            Append (Result, Attribute_Maps.Element (Position) & """" & ASCII.LF);
         end loop;
      end Add_Attributes;
   begin
      if V = null or else V.Doc.Nodes.Is_Empty then
         return "";
      end if;
      Todo.Append (1);
      Levels.Append (0);
      while not Todo.Is_Empty loop
         declare
            N     : constant Positive := Todo.Last_Element;
            Level : constant Natural := Levels.Last_Element;
            Space : constant String := "| " & Ada.Strings.Fixed."*" (Level, "  ");
         begin
            Todo.Delete_Last;
            Levels.Delete_Last;
            if V.Doc.Nodes (N).Kind = Text_Node and then In_Text = Level then
               Head (Result, Length (Result) - 2);
               Append (Result, V.Doc.Nodes (N).Text);
               Append (Result, """" & ASCII.LF);
            elsif not V.Doc.Nodes (N).Generated then
               In_Text := (if V.Doc.Nodes (N).Kind = Text_Node then Level else -1);
               case V.Doc.Nodes (N).Kind is
                  when Text_Node =>
                     Append (Result, Space & """" & V.Doc.Nodes (N).Text & """" & ASCII.LF);
                  when Element_Node =>
                     Append (Result, Space & (if V.Doc.Nodes (N).Namespace = SVG_Namespace then "<svg " else "<")
                             & V.Doc.Nodes (N).Tag_Name & ">" & ASCII.LF);
                     Add_Attributes (N, Level + 1);
                     for K in reverse 1 .. V.Doc.Nodes (N).Children.Last_Index loop
                        Todo.Append (V.Doc.Nodes (N).Children (K));
                        Levels.Append (Level + 1);
                     end loop;
               end case;
            end if;
         end;
      end loop;
      return To_String (Result);
   end Html5lib_Tree;

   function Kept_Trial_Count (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else Natural (View (H).Doc.Trials.Length));

   function Tree_Depth (H : Html_View_Handle) return Natural is
      V       : constant access constant Html_View := View (H);
      Deepest : Natural := 0;
      Levels  : Node_Index_Vectors.Vector;
   begin
      if V = null then
         return 0;
      end if;
      --  A parent comes before its children; html is one above body.
      for N in 1 .. Natural (V.Doc.Nodes.Length) loop
         declare
            Level : constant Natural :=
              (if V.Doc.Nodes (N).Parent = 0 then 0 else Levels.Element (V.Doc.Nodes (N).Parent) + 1);
         begin
            Levels.Append (Level);
            Deepest := Natural'Max (Deepest, Level);
         end;
      end loop;
      return Natural'Max (0, Deepest - 1);
   end Tree_Depth;

   function Inline_SVG_Source (H : Html_View_Handle; K : Positive) return String is
      V     : constant access constant Html_View := View (H);
      Count : Natural := 0;
   begin
      if V /= null then
         for N in 1 .. Natural (V.Doc.Nodes.Length) loop
            if V.Doc.Nodes (N).Kind = Element_Node and then V.Doc.Nodes (N).Namespace = SVG_Namespace
              and then not V.Doc.Nodes (N).In_SVG
            then
               Count := Count + 1;
               if Count = K then
                  return To_String (V.Doc.Nodes (N).Attrs.Svg_Source_Attr);
               end if;
            end if;
         end loop;
      end if;
      return "";
   end Inline_SVG_Source;

   --  The K-th svg element outside any other, or 0.
   function Outermost_SVG (V : access constant Html_View; K : Positive) return Natural is
      Count : Natural := 0;
   begin
      if V /= null then
         for N in 1 .. Natural (V.Doc.Nodes.Length) loop
            if V.Doc.Nodes (N).Kind = Element_Node and then V.Doc.Nodes (N).Namespace = SVG_Namespace
              and then not V.Doc.Nodes (N).In_SVG
            then
               Count := Count + 1;
               if Count = K then
                  return N;
               end if;
            end if;
         end loop;
      end if;
      return 0;
   end Outermost_SVG;

   function Drawn_From_Nodes (H : Html_View_Handle; K : Positive) return Boolean is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      return N /= 0 and then V.Doc.SVG_Drawings.Contains (N) and then V.Doc.SVG_Drawings (N).Drawn;
   end Drawn_From_Nodes;

   function Drawn_SVG_Source (H : Html_View_Handle; K : Positive) return String is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.Doc.SVG_Drawings.Contains (N) then
         return "";
      elsif V.Doc.SVG_Drawings (N).Drawn then
         return To_String (V.Doc.SVG_Drawings (N).Text);
      end if;
      return To_String (V.Doc.Nodes (N).Attrs.Svg_Source_Attr);
   end Drawn_SVG_Source;

   function Drawn_SVG_Color (H : Html_View_Handle; K : Positive) return Adi.Core.Color_8 is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.Doc.SVG_Drawings.Contains (N) then
         return (R => 0, G => 0, B => 0, A => 0);
      end if;
      return V.Doc.SVG_Drawings (N).Color;
   end Drawn_SVG_Color;

   function Drawn_SVG_Image (H : Html_View_Handle; K : Positive) return Adi.Image.Image_Handle is
      V : constant access constant Html_View := View (H);
      N : constant Natural := Outermost_SVG (V, K);
   begin
      if N = 0 or else not V.Doc.SVG_Drawings.Contains (N) then
         return Adi.Image.Null_Image_Handle;
      end if;
      declare
         D : constant SVG_Drawing := V.Doc.SVG_Drawings (N);
      begin
         return Images.Peek_Image
           (V.all, Images.Inline_SVG_Key
                     (To_String (if D.Drawn then D.Text_Digest else D.Source_Digest), D.Color));
      end;
   end Drawn_SVG_Image;

   function SVG_Text_Bytes (H : Html_View_Handle) return Natural is
     (if View (H) = null then 0 else View (H).Doc.SVG_Text_Bytes);

   function SVG_Tag_Name (Name : String) return String renames Markup.SVG_Tag_Name;
   function SVG_Attribute_Name (Name : String) return String renames Markup.SVG_Attribute_Name;

   function Foreign_Attribute_Namespace (Name : String) return String is
     (Markup.Attribute_Namespace'Image (Markup.Foreign_Attribute_Namespace (Name)));

   function Breaks_Out (Name, Raw_Tag : String) return Boolean renames Markup.Breaks_Out;

   procedure Read_Foreign_Tag
     (Raw_Tag      : String;
      Attributes   : out Unbounded_String;
      Self_Closing : out Boolean) is
   begin
      Markup.Read_Foreign_Tag (Raw_Tag, Attributes, Self_Closing);
   end Read_Foreign_Tag;

   function Phase_Of (P : Work_Phase_Name) return Work_Phase is
     (case P is
         when Parse_Share   => Parse_Phase,
         when Node_Share    => Node_Phase,
         when Cascade_Share => Cascade_Phase,
         when Layout_Share  => Layout_Phase,
         when Run_Share     => Run_Phase,
         when Float_Share   => Float_Phase);

   function Load_Units (H : Html_View_Handle; Phase : Work_Phase_Name) return Long_Long_Integer is
     (if View (H) = null then 0 else View (H).Load_Units (Phase_Of (Phase)));

   function Layout_Units (H : Html_View_Handle; Phase : Work_Phase_Name) return Long_Long_Integer is
     (if View (H) = null then 0 else View (H).Layout_Units (Phase_Of (Phase)));

   function Work_Weight (Phase : Work_Phase_Name) return Long_Long_Integer is
     (Work.Weight (Phase_Of (Phase)));

   function Work_Size (H : Html_View_Handle) return Long_Long_Integer is
     (if View (H) = null or else View (H).Doc = null then 0 else View (H).Doc.Work_Size);

   function Work_Budget (H : Html_View_Handle) return Long_Long_Integer is
     (if View (H) = null or else View (H).Doc = null then 0 else View (H).Doc.Work_Budget);

   function Size_Budget (Size : Long_Long_Integer) return Long_Long_Integer is
     (Work.Size_Budget (Size));

   procedure Set_Work_Budget (H : Html_View_Handle; Budget : Long_Long_Integer) is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr /= null then
         Html_View (Ptr.all).Test_Work_Budget := Budget;
      end if;
   end Set_Work_Budget;

   function Counts_Work return Boolean is (Adi.Build_Profile.Is_Development);

   procedure Set_Test_Fault (H : Html_View_Handle; Stage : Failure_Stage) is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr /= null then
         Html_View (Ptr.all).Test_Fault := Stage;
      end if;
   end Set_Test_Fault;

   function Document_Arena (H : Html_View_Handle) return Adi.CSS_Styles.Testing.Arena is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr = null or else Html_View (Ptr.all).Doc = null then
         return Adi.CSS_Styles.Testing.Global;
      end if;
      return Adi.CSS_Styles.Testing.Arena (Document_Values (Html_View (Ptr.all).Doc));
   end Document_Arena;

   function Open_Arena (H : Html_View_Handle) return Adi.CSS_Styles.Testing.Arena is
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr = null or else Html_View (Ptr.all).Doc = null
        or else not Adi.Value_Arenas.Is_Open (Html_View (Ptr.all).Doc.Values)
      then
         return Adi.CSS_Styles.Testing.Global;
      end if;
      return Adi.CSS_Styles.Testing.Arena (Html_View (Ptr.all).Doc.Values);
   end Open_Arena;

   function Tag_Default_Names_Arena (Tag : String) return Boolean is
     (Adi.CSS_Styles.Testing.Names_Arena (Cascade.Tag_Default_Slots (Tag)));

   procedure Corrupt_Item (H : Html_View_Handle; I : Positive) is
      function To_Pixel is new Ada.Unchecked_Conversion
        (Interfaces.Unsigned_32, Pixel_Type);
      Ptr : constant Widget_Access := Resolve_Handle (To_Widget_Handle (H));
   begin
      if Ptr /= null and then I <= Natural (Ptr.Items.Length) then
         Ptr.Items.Reference (I).Geometry.X := To_Pixel (16#7FC0_0000#);
      end if;
   end Corrupt_Item;

end Adi.Widget.Html_View.Testing;
