--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Text_IO;                    use Ada.Text_IO;
with Ada.Strings.Unbounded;          use Ada.Strings.Unbounded;

with Adi.Build_Profile;
with Adi.Core;                       use Adi.Core;
with Adi.CSS_Calc;
with Adi.CSS_Parser.Testing;
with Adi.CSS_Styles;                 use Adi.CSS_Styles;
use Adi.CSS_Styles.Store_Statistics;
with Adi.CSS_Styles.Testing;
with Adi.Image;
with Adi.Resolved_Styles;
with Adi.Resolved_Styles.Testing;
with Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget.Label;
with Adi.Widget_Styles;              use Adi.Widget_Styles;
with Test_Support;                   use Test_Support;

--  A document's values (every value store, text, gradients, paints,
--  dash arrays, grid lines and their sets, calc() expressions) live in
--  its own value arena, and its resolved styles in the region that goes
--  with it: navigating leaves the global stores as they were, one
--  document's budget refuses it alone, what the view or the application
--  kept of a document gone reads as none or as the default style, and
--  what is global by design (tag defaults, the view's own styles, the
--  application's callbacks) stays global.
procedure Document_Values_Test is

   package HV renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;
   package VA renames Adi.CSS_Styles.Testing;
   package RT renames Adi.Resolved_Styles.Testing;
   package RS renames Adi.Resolved_Styles;
   use type RS.Resolved_Handle;
   use type HV.Html_View_Handle;
   use type VA.Arena;
   use type Adi.Image.Image_Handle;

   function Img (K : Integer) return String is
     (Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left));

   procedure Show (V : HV.Html_View_Handle; Width : Pixel_Type := 400.0) is
   begin
      Adi.Widget.Set_Geometry (HV."+" (V), (X => 0.0, Y => 0.0, Width => Width, Height => 300.0));
      Adi.Widget.Build_Items (HV."+" (V));
   end Show;

   procedure Load (V : HV.Html_View_Handle; Source : String) is
   begin
      HV.Set_HTML (V, Source);
      Show (V);
   end Load;

   --  Every capped global store, and the background images naming a
   --  gradient.
   type Capped_Counts is record
      Gradients, Paints, Dashes, Lines, Line_Sets, Backgrounds, Calc : Natural;
   end record;

   function Take return Capped_Counts is
     ((Gradients   => Interned_Gradients,
       Paints      => Interned_Paints,
       Dashes      => Interned_Dash_Arrays,
       Lines       => Entries (Grid_Line_Store),
       Line_Sets   => Entries (Grid_Line_Set_Store),
       Backgrounds => Entries (Background_Image_Store),
       Calc        => Adi.CSS_Calc.Node_Count));

   function Image (C : Capped_Counts) return String is
     (C.Gradients'Image & C.Paints'Image & C.Dashes'Image & C.Lines'Image
      & C.Line_Sets'Image & C.Backgrounds'Image & C.Calc'Image);

   --  A document of Count distinct values of every capped kind from
   --  Seed: a gradient on currentcolor, a calc() width, grid lines past
   --  the inline range, an SVG paint naming a url and a dash list.
   function Hostile (Seed, Count : Natural) return String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><style>");
      B : Unbounded_String;
   begin
      for K in Seed .. Seed + Count - 1 loop
         Append (S, ".g" & Img (K) & "{background-image:linear-gradient(" & Img (K mod 360)
                 & "deg,rgb(" & Img (K mod 256) & "," & Img (K / 256 mod 256)
                 & ",7),currentcolor " & Img (K mod 97) & "%);color:rgb(1,2,"
                 & Img (K mod 256) & ");width:calc(" & Img (K) & "% - "
                 & Img (K mod 50) & "px);grid-row-start:" & Img (600_000_000 + K)
                 & ";grid-column-end:span " & Img (600_000_000 + K) & "}"
                 & ".s" & Img (K) & "{fill:rgb(" & Img (K mod 256) & ",9,"
                 & Img (K / 256 mod 256) & ");stroke:url(#p" & Img (K)
                 & ") rgb(3,4,5);stroke-dasharray:" & Img (K) & "px 2px 1px}");
         Append (B, "<div class=""g" & Img (K) & """>g</div><svg width=""4"" height=""4"">"
                 & "<rect class=""s" & Img (K) & """ width=""4"" height=""4""/></svg>");
      end loop;
      return To_String (S) & "</style><body style=""display:grid"">" & To_String (B)
        & "</body>";
   end Hostile;

   --  A document whose canvas is a gradient of angle Angle.
   function Canvas (Angle : Natural; Red : Natural := 10) return String is
     ("<html style=""background-image:linear-gradient(" & Img (Angle) & "deg,rgb("
      & Img (Red) & ",20,30),rgb(1,2,3))""><p id=p>x</p>");

   --  The first item a gradient paints, and its gradient: null when none.
   function Canvas_Gradient
     (V : HV.Html_View_Handle; It : out Adi.Widget.Item)
      return access constant Linear_Gradient_Value
   is
   begin
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         It := Adi.Widget.Get_Item (HV."+" (V), K);
         if It.Has_Style_Override
           and then Adi.Resolved_Styles.Ref (It.Style_Override).Background_Image.Kind
                      = Linear_Gradient_Image
         then
            return Gradient_Of
              (Adi.Resolved_Styles.Ref (It.Style_Override).Background_Image.Gradient);
         end if;
      end loop;
      return null;
   end Canvas_Gradient;

   --  The gradient S's background names, or null: none, or of a document
   --  gone, or no gradient at all.
   function Grad (S : Resolved_Style) return access constant Linear_Gradient_Value is
     (if S.Background_Image.Kind = Linear_Gradient_Image
      then Gradient_Of (S.Background_Image.Gradient) else null);

   function Red_Blue (S : Resolved_Style) return Boolean is
     (Grad (S) /= null and then Grad (S).Stop_Count = 2
      and then Grad (S).Stops (1).Color = C (Red) and then Grad (S).Stops (2).Color = C (Blue));

   --  What Adi.Resolved_Styles holds allocated for regions, as its own
   --  allocations and frees count it, and whether it is back at Mark.
   type Region_Mark is record
      Regions, Bytes : Natural;
   end record;

   function Mark return Region_Mark is
     ((RT.Allocated_Regions, RT.Allocated_Region_Bytes));

   function Freed_To (M : Region_Mark) return Boolean is (Mark = M);

   function Image (M : Region_Mark) return String is
     (M.Regions'Image & M.Bytes'Image);

   ---------------------------------------------------------------------

   --  Tag defaults are made the first time a document asks, inside its
   --  scope; they are kept for every document and must be global. First
   --  in the process, so that they are made here.
   type Tag_List is array (Positive range <>) of Unbounded_String;

   procedure Test_Tag_Defaults is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Fresh : constant HV.Html_View_Handle := HV.Create_Handle;
      Tags  : constant String :=
        "<h1>h</h1><p><b>b</b><i>i</i><code>c</code></p><ul><li>l</li></ul>"
        & "<table><tr><td>t</td></tr></table><svg width=9 height=9><rect width=9 height=9/>"
        & "</svg><pre>p</pre><blockquote>q</blockquote><a href=x>a</a>";
   begin
      Section ("tag defaults are global, made inside a document's scope");
      --  Every kind a scope sees goes to its arena: the defaults, made
      --  here for the first time in the process, would go too but for
      --  their Global_Values scope.
      Load (V, "<style>p{width:calc(50% - 3px)}</style>" & Tags);
      Assert (HVT.Open_Arena (V) /= VA.Global, "the document has an arena");
      for Tag of Tag_List'
                 [To_Unbounded_String ("html"), To_Unbounded_String ("body"),
                  To_Unbounded_String ("h1"), To_Unbounded_String ("b"),
                  To_Unbounded_String ("ul"), To_Unbounded_String ("li"),
                  To_Unbounded_String ("table"), To_Unbounded_String ("td"),
                  To_Unbounded_String ("svg"), To_Unbounded_String ("rect"),
                  To_Unbounded_String ("pre"), To_Unbounded_String ("a")]
      loop
         Assert (not HVT.Tag_Default_Names_Arena (To_String (Tag)),
                 To_String (Tag) & "'s defaults name no arena");
      end loop;
      Load (V, "<p>between</p>");
      Load (V, Tags);
      Load (Fresh, Tags);
      Assert (HVT.Document_Tree (V) = HVT.Document_Tree (Fresh)
              and then Adi.Widget.Item_Count (HV."+" (V))
                         = Adi.Widget.Item_Count (HV."+" (Fresh)),
              "after the first document is released, a second lays out as in a "
              & "fresh view");
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         if Adi.Widget.Get_Item (HV."+" (V), K).Geometry
              /= Adi.Widget.Get_Item (HV."+" (Fresh), K).Geometry
         then
            Assert (False, "item" & K'Image & " lies where a fresh view lays it");
         end if;
      end loop;
   end Test_Tag_Defaults;

   --  The view's own part styles, resolved the first time inside the
   --  document's work (a sheet's media queries read the main part,
   --  layout the text part), are the application's: a gradient they take
   --  to their currentcolor is global, and reads right after the
   --  document goes, for the view and for a widget sharing the style.
   procedure Test_Own_Styles is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Twin  : constant Adi.Widget.Label.Label_Handle :=
        Adi.Widget.Label.Create_Handle ("twin");
      Stops : Gradient_Stop_Array;

      function Own (W : Adi.Widget.Widget_Handle; P : Adi.Widget.Part_Kind)
        return Resolved_Style is
        (Adi.Resolved_Styles.Ref (Adi.Widget.Get_Resolved_Part_Handle (W, P)).all);

      function Right (S : Resolved_Style) return Boolean is
        (Grad (S) /= null and then VA.Arena_Of (S.Background_Image.Gradient) = VA.Global
         and then Grad (S).Angle = 77.0
         and then Grad (S).Stops (1).Color = RGB (201, 7, 9));
   begin
      Section ("the view's own styles, resolved inside a document's work, are global");
      Stops (1) := Gradient_Stop_Auto (C (Current_Color));
      Stops (2) := Gradient_Stop_Auto (RGB (1, 99, 2));
      declare
         Style : constant Widget_Style :=
           From (Style_Rules'(Color            => Set (RGB (201, 7, 9)),
                              Background_Image => Set_Bg_Image (Linear_Gradient (77.0, Stops, 2)),
                              others           => <>)).Build;
      begin
         Adi.Widget.Set_Part_Style (HV."+" (V), Adi.Widget.Main_Part, Style);
         Adi.Widget.Set_Part_Style (HV."+" (V), Adi.Widget.Text_Part, Style);
         Adi.Widget.Set_Part_Style (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part, Style);
      end;
      Load (V, "<p>own</p>");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Main_Part)),
              "the main part's gradient, taken to its colour, is global");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Text_Part)), "and the text part's");
      Load (V, "<p>next</p>");
      Load (V, "<p>third</p>");
      Assert (Right (Own (HV."+" (V), Adi.Widget.Main_Part))
              and then Right (Own (HV."+" (V), Adi.Widget.Text_Part)),
              "and reads right after the documents go");
      Assert (Right (Own (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part)),
              "as it does for a widget sharing the style");
   end Test_Own_Styles;

   ---------------------------------------------------------------------
   --  Every global store
   ---------------------------------------------------------------------

   type Value_Counts is array (Value_Store_Name) of Natural;

   --  What every process-wide style store holds.
   type All_Counts is record
      Values    : Value_Counts;
      Texts, Gradients, Dashes, Calc, Resolved, Rule_Sets, Styles : Natural;
   end record;

   function Take_All return All_Counts is
     ((Values    => [for S in Value_Store_Name => Entries (S)],
       Texts     => Interned_Texts,
       Gradients => Interned_Gradients,
       Dashes    => Interned_Dash_Arrays,
       Calc      => Adi.CSS_Calc.Node_Count,
       Resolved  => RS.Entry_Count,
       Rule_Sets => Interned_Rule_Sets,
       Styles    => Adi.Widget_Styles.Interned_Styles));

   --  The stores that differ, each as before -> now.
   function Differences (Before, Now : All_Counts) return String is
      Result : Unbounded_String;
      procedure Note (Name : String; B, N : Natural) is
      begin
         if B /= N then
            Append (Result, " " & Name & B'Image & " ->" & N'Image);
         end if;
      end Note;
   begin
      for S in Value_Store_Name loop
         Note (Store_Key (S), Before.Values (S), Now.Values (S));
      end loop;
      Note ("text", Before.Texts, Now.Texts);
      Note ("gradients", Before.Gradients, Now.Gradients);
      Note ("dash_arrays", Before.Dashes, Now.Dashes);
      Note ("calc", Before.Calc, Now.Calc);
      Note ("resolved", Before.Resolved, Now.Resolved);
      Note ("rule_sets", Before.Rule_Sets, Now.Rule_Sets);
      Note ("styles", Before.Styles, Now.Styles);
      return To_String (Result);
   end Differences;

   --  A document of Count distinct values of every kind the capped
   --  stores leave out, and distinct text, from Seed.
   function Every_Kind (Seed, Count : Natural) return Unbounded_String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><style>");
      B : Unbounded_String;
   begin
      for K in Seed .. Seed + Count - 1 loop
         declare
            N : constant String := Img (K);
            F : constant String := Img (K mod 1000);
         begin
            Append (S, ".e" & N & "{color:rgba(" & Img (K mod 256) & ",3," & Img (K / 256 mod 256)
                    & ",.5);padding:1." & F & "px 2.5px;width:1" & F & ".5px;"
                    & "border:1." & F & "px dashed rgba(9," & Img (K mod 256) & ",2,.25);"
                    & "border-radius:2." & F & "px;gap:3." & F & "px;"
                    & "box-shadow:1px 2px 3." & F & "px rgba(1,2,3,.5);"
                    & "transition:opacity 1." & F & "s;opacity:.3" & F & ";"
                    & "position:relative;top:4." & F & "px;line-height:1." & F & ";"
                    & "flex-basis:5." & F & "px;object-position:6." & F & "px 20%;"
                    & "background-image:url(bg-" & N & ".png);font-family:fam-" & N & ";"
                    & "list-style-type:""m-" & N & """;list-style-image:url(li-" & N & ".png);"
                    & "mask-size:7." & F & "px;order:-" & N & ";z-index:-" & N & ";"
                    & "margin-left:8." & F & "px;display:grid;"
                    & "grid-template-columns:[c" & N & "] 9." & F & "px 1fr;"
                    & "grid-template-rows:[r" & N & "] 1px;"
                    & "grid-template-areas:""a" & N & " b" & N & """}"
                    & ".e" & N & ">i{grid-area:a" & N & "}"
                    & ".e" & N & "::before{content:""before-" & N & """}"
                    & ".e" & N & ":hover{color:rgba(40,50," & Img (K mod 256) & ",.75)}");
            Append (B, "<div class=""e" & N & """><i>i</i><ul><li>l</li></ul>"
                    & "<svg width=""4"" height=""4""><rect fill=""url(#p" & N & ") rgb(1,2,3)"""
                    & " width=""4"" height=""4""/></svg></div>"
                    & "<p style=""text-indent:1." & F & "px;--v" & N & ":2." & F
                    & "px;padding-top:var(--v" & N & ")"" title=""t-" & N & """>p</p>");
         end;
      end loop;
      return S & "</style><body>" & B & "</body>";
   end Every_Kind;

   --  A document of Count distinct calc() media queries and feature
   --  queries from Seed, in mixed units so that none folds to a length.
   function Query_Calc (Seed, Count : Natural; Terms : Positive := 1) return Unbounded_String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><style>");
   begin
      for K in Seed .. Seed + Count - 1 loop
         Append (S, "@media (min-width:calc(" & Img (K) & "px");
         for T in 1 .. Terms loop
            Append (S, " + " & Img (T) & "em");
         end loop;
         Append (S, ")){.q" & Img (K) & "{color:red}}"
                 & "@supports (width:calc(" & Img (K) & "px + 2em)){.s" & Img (K)
                 & "{color:blue}}");
      end loop;
      Append (S, "</style><p class=q1>q</p>");
      return S;
   end Query_Calc;

   --  Laid out at two widths, then the pointer passed over it.
   procedure Visit (V : HV.Html_View_Handle; Source : String) is
   begin
      HV.Set_HTML (V, Source);
      Show (V, 400.0);
      Show (V, 900.0);
      for Y in 0 .. 6 loop
         for X in 0 .. 4 loop
            Adi.Widget.On_Mouse_Move (HV."+" (V), X => Pixel_Type (X) * 200.0,
                                      Y => Pixel_Type (Y) * 40.0);
            Adi.Widget.Build_Items (HV."+" (V));
         end loop;
      end loop;
      Adi.Widget.On_Mouse_Move (HV."+" (V), X => -1.0, Y => -1.0);
      Adi.Widget.Build_Items (HV."+" (V));
   end Visit;

   function Read_File (Path : String) return String is
      package SIO renames Ada.Streams.Stream_IO;
      F : SIO.File_Type;
   begin
      SIO.Open (F, SIO.In_File, Path);
      declare
         S : String (1 .. Natural (SIO.Size (F)));
      begin
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
         return S;
      end;
   end Read_File;

   Page_Dir : constant String := "tests/html/layout";

   --  The golden pages' sheets, as the application hands them over.
   function Page_Resource (H : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (H);
      Path : constant String := Page_Dir & "/" & URI;
      use type Ada.Directories.File_Kind;
   begin
      return (if Ada.Directories.Exists (Path)
                and then Ada.Directories.Kind (Path) = Ada.Directories.Ordinary_File
              then Read_File (Path) else "");
   end Page_Resource;

   --  Each page under tests/html, Visit'ed in V.
   procedure Visit_Pages (V : HV.Html_View_Handle; Pages : out Natural) is
      procedure Visit_Dir (Dir : String) is
         use Ada.Directories;
         Search : Search_Type;
         Found  : Directory_Entry_Type;
      begin
         Start_Search (Search, Dir, "*.html", [Ordinary_File => True, others => False]);
         while More_Entries (Search) loop
            Get_Next_Entry (Search, Found);
            Visit (V, Read_File (Full_Name (Found)));
            Pages := Pages + 1;
         end loop;
         End_Search (Search);
      end Visit_Dir;
   begin
      Pages := 0;
      Visit_Dir ("tests/html");
      Visit_Dir (Page_Dir);
   end Visit_Pages;

   --  A document making every tag's defaults, in standards and quirks.
   Every_Tag : constant String :=
     "<ul><li>u</li></ul><ol><li>o</li></ol><center>c</center><table><caption>t</caption>"
     & "<tr><td>d</td></tr></table><pre>p</pre><sub>s</sub><sup>s</sup><img src=x.png>"
     & "<div>d</div><b>b</b>";

   --  The test pages and documents of every kind, then cleared: every
   --  global store holds what it held before, the application's own
   --  (the view's styles, the tags' defaults made for every document,
   --  each made by a first visit).
   procedure Test_Every_Store is
      V       : constant HV.Html_View_Handle := HV.Create_Handle;
      Before  : All_Counts;
      Pages   : Natural;
      Arenas  : Natural;
   begin
      Section ("pages and hostile documents of every kind, media and feature queries' "
               & "calc() among them, leave every global store as it was");
      HV.Set_On_Load_Resource (V, Page_Resource'Unrestricted_Access);
      HV.Set_Default_Stylesheet_String (V, Read_File (Page_Dir & "/default.css"));
      --  A feature query opens the parser's probe arena, which stays.
      Visit (V, "<!DOCTYPE html><style>@supports (display:grid){p{color:red}}</style>"
             & Every_Tag);
      Visit (V, Every_Tag);
      HV.Clear (V);
      Show (V);
      Before := Take_All;
      --  The cleared view's default sheet is read into an arena of its
      --  own, as a document's sheets are.
      Arenas := VA.Live_Arenas;
      Visit_Pages (V, Pages);
      for K in 0 .. 49 loop
         Visit (V, To_String (Every_Kind (100_000 + K * 20, 20)));
      end loop;
      for K in 0 .. 19 loop
         Visit (V, To_String (Query_Calc (300_000 + K * 50, 50)));
      end loop;
      Assert (Pages >= 40, "the test pages are read:" & Pages'Image);
      Assert (HV.Statistics (V).Value_Bytes > 0 and then HV.Statistics (V).Values_Refused = 0,
              "the last document's values are its arena's, none refused:"
              & HV.Statistics (V).Value_Bytes'Image);
      HV.Clear (V);
      Show (V);
      Assert (Take_All = Before, "every global store as it was:" & Differences (Before, Take_All));
      Assert (VA.Live_Arenas = Arenas, "and no arena left open:" & Arenas'Image
              & VA.Live_Arenas'Image);
   end Test_Every_Store;

   procedure Test_Navigations is
      V        : constant HV.Html_View_Handle := HV.Create_Handle;
      Start    : constant Capped_Counts := Take;
      Live     : constant Natural := VA.Live_Arenas;
      Resolved : constant Natural := RS.Entry_Count;
      Regions  : constant Natural := RT.All_Region_Entries;
      Gen      : constant Natural := RS.Generation;
      Before   : constant Region_Mark := Mark;
   begin
      Section ("navigating between distinct hostile documents leaves the capped stores");
      for K in 0 .. 59 loop
         Load (V, Hostile (K * 25, 25));
         Assert (VA.Live_Arenas = Live + 1, "one arena at a time" & K'Image);
         Assert (RS.Entry_Count = Resolved, "and the resolved store as it was" & K'Image);
      end loop;
      Assert (RT.All_Region_Entries > Regions
              and then HV.Statistics (V).Resolved_Entries = RT.All_Region_Entries - Regions,
              "the document's resolved styles are its region's:"
              & HV.Statistics (V).Resolved_Entries'Image);
      HV.Clear (V);
      Show (V);
      Assert (Take = Start, "every capped global store as it was:" & ASCII.LF
              & Image (Start) & ASCII.LF & Image (Take));
      Assert (VA.Live_Arenas = Live, "the cleared view holds no arena");
      Assert (RS.Entry_Count = Resolved and then RS.Generation = Gen
              and then RT.All_Region_Entries = Regions,
              "nor any resolved style, and the store never cleared");
      Assert (Freed_To (Before), "every document's region is freed:" & Image (Before)
              & " /" & Image (Mark));
   end Test_Navigations;

   procedure Test_Release is
      V    : constant HV.Html_View_Handle := HV.Create_Handle;
      Live : constant Natural := VA.Live_Arenas;
      A    : VA.Arena;
   begin
      Section ("a document's arena goes with it");
      Load (V, Hostile (5000, 3));
      A := HVT.Open_Arena (V);
      Assert (VA.Is_Open (A) and then VA.Live_Arenas = Live + 1
              and then VA.Value_Count (A) > 0,
              "a document with values opens an arena and fills it");
      Load (V, Hostile (5100, 3));
      Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live + 1,
              "Set_HTML releases the old one (Replace)");
      A := HVT.Open_Arena (V);
      HV.Clear (V);
      Assert (not VA.Is_Open (A) and then VA.Live_Arenas = Live, "Clear releases it");
      Load (V, "");
      Assert (VA.Live_Arenas = Live, "an empty document opens none");
   end Test_Release;

   procedure Test_Budget is
      Filler  : constant HV.Html_View_Handle := HV.Create_Handle;
      Reader  : constant HV.Html_View_Handle := HV.Create_Handle;
      Start   : constant Capped_Counts := Take;
      Sheet   : Unbounded_String;
      Found   : Boolean;
      Stops   : Gradient_Stop_Array;
      --  Past the budget whatever the entry: each is charged its value
      --  and 150 bytes; a rule names a gradient and a list marker of 400
      --  characters (charged twice).
      Count   : constant := 40_000;
      Marker  : constant String (1 .. 400) := [others => 'm'];
   begin
      Section ("a document filling its budget is refused alone");
      Append (Sheet, "<style>.x{background-image:linear-gradient(red,blue)}#s0{width:7px}");
      for K in 1 .. Count loop
         Append (Sheet, ".g" & Img (K) & "{background-image:linear-gradient(rgb("
                 & Img (K mod 256) & "," & Img (K / 256 mod 256) & ",9),red);"
                 & "list-style-type:'" & Marker & Img (K) & "'}");
      end loop;
      --  Past the budget, each naming a gradient not held: a rule of its
      --  own; one after an earlier declaration of the property in its
      --  rule; a shorthand; an !important one; one through var(); and a
      --  feature query.
      Append (Sheet, "#t.x{background-image:linear-gradient(rgb(9,9,250),rgb(1,250,1))}"
              & "#u{background-image:linear-gradient(red,blue);color:rgb(1,2,3);"
              & "background-image:linear-gradient(rgb(9,9,251),rgb(1,250,2))}"
              & "#v{background-color:rgb(4,4,4)}"
              & "#v{background:linear-gradient(rgb(9,9,252),rgb(1,250,3)) rgb(5,5,5)}"
              & "#w{background-image:linear-gradient(red,blue)}"
              & "#w{background-image:linear-gradient(rgb(9,9,253),rgb(1,250,4)) !important}"
              & "#y{--g:linear-gradient(rgb(9,9,254),rgb(1,250,5));"
              & "background-image:linear-gradient(red,blue);background-image:var(--g)}"
              & "@supports (background-image:linear-gradient(rgb(3,1,4),rgb(1,5,9)))"
              & "{#s{width:7px}#s2{width:8.25px}}"
              & "</style><p id=t class=x>t</p><p id=u>u</p><p id=v>v</p><p id=w>w</p>"
              & "<p id=y>y</p><p id=s>s</p><p id=s2>s</p>");
      Load (Filler, To_String (Sheet));
      declare
         A : constant VA.Arena := HVT.Open_Arena (Filler);
         S : constant Resolved_Style := HVT.Element_Style (Filler, "t", Found);
         G : constant access constant Linear_Gradient_Value := Grad (S);
         Found_U, Found_V, Found_W, Found_Y, Found_S, Found_S2 : Boolean;
         U  : constant Resolved_Style := HVT.Element_Style (Filler, "u", Found_U);
         V  : constant Resolved_Style := HVT.Element_Style (Filler, "v", Found_V);
         W  : constant Resolved_Style := HVT.Element_Style (Filler, "w", Found_W);
         Y  : constant Resolved_Style := HVT.Element_Style (Filler, "y", Found_Y);
         Sq : constant Resolved_Style := HVT.Element_Style (Filler, "s", Found_S);
         Sq2 : constant Resolved_Style := HVT.Element_Style (Filler, "s2", Found_S2);
      begin
         Assert (VA.Refused (A) > 0, "the document's arena refuses past its budget:"
                 & VA.Refused (A)'Image);
         Assert (HV.Statistics (Filler).Values_Refused = VA.Refused (A)
                 and then HV.Statistics (Filler).Value_Bytes = VA.Value_Bytes (A),
                 "Statistics reports them and what the values are charged");
         Assert (Found and then G /= null and then G.Stops (1).Color = C (Red)
                 and then G.Stops (2).Color = C (Blue),
                 "a declaration naming a refused value is dropped: the element keeps "
                 & "the gradient of the rule before it");
         Assert (Found_U and then Red_Blue (U) and then U.Color = RGB (1, 2, 3),
                 "the rule's earlier declarations stand");
         Assert (Found_V and then V.Background_Image.Kind = No_Image
                 and then V.Background_Color = RGB (4, 4, 4),
                 "a shorthand naming one is dropped whole");
         Assert (Found_W and then Red_Blue (W), "so is an !important one");
         Assert (Found_Y and then Red_Blue (Y), "and one through var()");
         Assert (Found_S and then Sq.Width.Kind = Fixed and then Sq.Width.Size = Px (7),
                 "a feature query does not depend on the budget: its rule applies a held value");
         Assert (Found_S2 and then not (Sq2.Width.Kind = Fixed and then Sq2.Width.Size = Px (8.25)),
                 "and its declaration naming a new value is refused like any other");
         --  A refused gradient reads as none while its declaration is
         --  read: a background of none, global as `background-image:
         --  none` is, held once for the process.
         Assert ((Take with delta Backgrounds => Start.Backgrounds) = Start
                 and then Take.Backgrounds <= Start.Backgrounds + 1,
                 "the global stores take none of it:" & Image (Start)
                 & " /" & Image (Take));
      end;

      Load (Reader, "<p id=n style=""background-image:linear-gradient(rgb(9,8,7),"
                    & "rgb(1,2,251));stroke-dasharray:3 7777;width:calc(50% - 7.5px)"">n</p>");
      declare
         S : constant Resolved_Style := HVT.Element_Style (Reader, "n", Found);
      begin
         Assert (Found and then Grad (S) /= null
                 and then S.Stroke_Dasharray /= No_Dashes and then S.Width.Kind = Fixed,
                 "a second view keeps interning while the first is full");
         Assert (VA.Refused (HVT.Open_Arena (Reader)) = 0, "and refuses nothing");
      end;

      Stops (1) := Gradient_Stop_Auto (RGB (3, 250, 4));
      Stops (2) := Gradient_Stop_Auto (RGB (250, 3, 4));
      declare
         B : constant Background_Image_Value := Linear_Gradient (12.0, Stops, 2);
      begin
         Assert (B.Kind = Linear_Gradient_Image and then VA.Arena_Of (B.Gradient) = VA.Global
                 and then Interned_Gradients = Start.Gradients + 1,
                 "and so does the application, in the global stores");
      end;
      HV.Clear (Filler);
   end Test_Budget;

   --  Past its budget a document's refused declarations cost work
   --  linear in its declarations: counted as reads, not timed.
   procedure Test_Refusal_Work is
      use type Adi.CSS_Parser.Testing.Count;
      V : constant HV.Html_View_Handle := HV.Create_Handle;

      --  Enough gradients to fill the budget, then Rules. The documents
      --  are megabytes: built on the heap, never concatenated as Strings.
      function Full (Rules : Unbounded_String) return Unbounded_String is
         S : Unbounded_String := To_Unbounded_String ("<style>");
         Marker : constant String (1 .. 400) := [others => 'm'];
      begin
         for K in 1 .. 40_000 loop
            Append (S, ".f" & Img (K) & "{background-image:linear-gradient(rgb("
                    & Img (K mod 256) & "," & Img (K / 256 mod 256) & ",3),red);"
                    & "list-style-type:'" & Marker & Img (K) & "'}");
         end loop;
         Append (S, Rules);
         Append (S, "</style><p id=q class=r>q</p>");
         return S;
      end Full;

      --  One rule of N pairs, an accepted colour and a new gradient.
      function One_Rule (N : Positive) return Unbounded_String is
         S : Unbounded_String := To_Unbounded_String ("#q{");
      begin
         for K in 1 .. N loop
            Append (S, "color:rgb(" & Img (K mod 256) & ",1,2);background-image:"
                    & "linear-gradient(rgb(" & Img (K mod 256) & "," & Img (K / 256)
                    & ",77),blue);");
         end loop;
         Append (S, "}");
         return S;
      end One_Rule;

      --  N rules, each with one new gradient.
      function Many_Rules (N : Positive) return Unbounded_String is
         S : Unbounded_String;
      begin
         for K in 1 .. N loop
            Append (S, ".r{color:red;background-image:linear-gradient(rgb("
                    & Img (K mod 256) & "," & Img (K / 256) & ",88),blue)}");
         end loop;
         return S;
      end Many_Rules;

      function Reads (Source : Unbounded_String) return Natural is
         Before : constant Adi.CSS_Parser.Testing.Count :=
           Adi.CSS_Parser.Testing.Declaration_Reads;
      begin
         Load (V, To_String (Source));
         Assert (HV.Statistics (V).Values_Refused > 0,
                 "the filler takes the document past its budget:"
                 & HV.Statistics (V).Values_Refused'Image);
         return Natural (Adi.CSS_Parser.Testing.Declaration_Reads - Before);
      end Reads;

      N : constant := 400;
      One_N, One_2N, Many_N, Many_2N : Natural;
   begin
      Section ("refused declarations cost work linear in a rule's declarations");
      --  The reads are counted in a development build alone.
      if not Adi.Build_Profile.Is_Development then
         return;
      end if;
      One_N  := Reads (Full (One_Rule (N)));
      One_2N := Reads (Full (One_Rule (2 * N)));
      Assert (One_2N - One_N <= 2 * (2 * N),
              "a rule twice as long, its gradients refused, reads at most twice its "
              & "added declarations more:" & One_N'Image & One_2N'Image);
      Many_N  := Reads (Full (Many_Rules (N)));
      Many_2N := Reads (Full (Many_Rules (2 * N)));
      Assert (Many_2N - Many_N <= 2 * (2 * N),
              "and twice the rules, one refusal each:" & Many_N'Image & Many_2N'Image);
      HV.Clear (V);
   end Test_Refusal_Work;

   procedure Test_Same_Index is
      One, Two : constant HV.Html_View_Handle := HV.Create_Handle;
      It1, It2 : Adi.Widget.Item;
   begin
      Section ("two views hold the same local index for different values");
      Load (One, Canvas (11));
      Load (Two, Canvas (22));
      declare
         G1 : constant access constant Linear_Gradient_Value := Canvas_Gradient (One, It1);
         G2 : constant access constant Linear_Gradient_Value := Canvas_Gradient (Two, It2);
      begin
         Assert (G1 /= null and then G2 /= null, "both canvases are gradients");
         if G1 = null or else G2 = null then
            return;
         end if;
         declare
            H1 : constant Gradient_Id :=
              Adi.Resolved_Styles.Ref (It1.Style_Override).Background_Image.Gradient;
            H2 : constant Gradient_Id :=
              Adi.Resolved_Styles.Ref (It2.Style_Override).Background_Image.Gradient;
         begin
            Assert (VA.Gradient_Index (H1) = VA.Gradient_Index (H2)
                    and then VA.Arena_Of (H1) /= VA.Arena_Of (H2),
                    "the same index in two arenas:" & VA.Gradient_Index (H1)'Image);
            Assert (G1.Angle = 11.0 and then G2.Angle = 22.0, "each reads its own value");
         end;
      end;
   end Test_Same_Index;

   procedure Test_Stale is
      V  : constant HV.Html_View_Handle := HV.Create_Handle;
      It : Adi.Widget.Item;
   begin
      Section ("what a navigated-away document left reads as the default style");
      Load (V, Canvas (33));
      Assert (Canvas_Gradient (V, It) /= null, "the canvas is a gradient");
      Load (V, "<p>next</p>");
      Assert (not RS.Is_Held (It.Style_Override)
              and then RS.Ref (It.Style_Override).all = Resolved_Style'(others => <>),
              "a kept item's style reads as the default style");
      Assert (Canvas_Gradient (V, It) = null, "the view's items name none of it");
   end Test_Stale;

   --  More navigations than there are arena numbers: the view's numbers
   --  come round, and what it shows is each time the document it holds.
   procedure Test_Reuse is
      V      : constant HV.Html_View_Handle := HV.Create_Handle;
      It     : Adi.Widget.Item;
      Kept   : Adi.Widget.Item;
      Wrong  : Natural := 0;
      Misread : Natural := 0;
      First  : VA.Arena;
      Reused : Boolean := False;
      Before : constant Region_Mark := Mark;
   begin
      Section ("arena numbers reused over 1,100 navigations");
      for K in 1 .. 1_100 loop
         Load (V, Canvas (K mod 360, K mod 256));
         if K = 1 then
            First := HVT.Open_Arena (V);
            Assert (Canvas_Gradient (V, Kept) /= null, "the first canvas is kept");
         elsif HVT.Open_Arena (V) = First then
            Reused := True;
         end if;
         if K > 1 and then RS.Ref (Kept.Style_Override).all /= Resolved_Style'(others => <>) then
            Misread := Misread + 1;
         end if;
         declare
            G : constant access constant Linear_Gradient_Value := Canvas_Gradient (V, It);
         begin
            if G = null or else G.Angle /= Float (K mod 360)
              or else G.Stops (1).Color /= RGB (K mod 256, 20, 30)
            then
               Wrong := Wrong + 1;
            end if;
         end;
      end loop;
      Assert (Reused, "the first number is taken again");
      Assert (Wrong = 0, "every navigation shows its own document:" & Wrong'Image);
      Assert (Misread = 0 and then not RS.Is_Held (Kept.Style_Override),
              "an item kept from the first reads the default style after each, never a "
              & "later document's:" & Misread'Image);
      Assert (RT.Allocated_Regions = Before.Regions + 1,
              "one region at a time is allocated");
      HV.Clear (V);
      Assert (Freed_To (Before), "cleared, every one of them is freed:" & Image (Before)
              & " /" & Image (Mark));
   end Test_Reuse;

   --  500 distinct navigations: the global stores stay where they were
   --  all along.
   procedure Test_Many_Navigations is
      V      : constant HV.Html_View_Handle := HV.Create_Handle;
      Before : All_Counts;
      Moved  : Natural := 0;
   begin
      Section ("500 distinct navigations leave every global store flat");
      Load (V, To_String (Every_Kind (200_000, 2)));
      HV.Clear (V);
      Show (V);
      Before := Take_All;
      for K in 1 .. 500 loop
         Load (V, To_String (Every_Kind (200_000 + K * 2, 2)));
         if K mod 100 = 0 and then Take_All /= Before then
            Moved := Moved + 1;
         end if;
      end loop;
      HV.Clear (V);
      Show (V);
      Assert (Moved = 0 and then Take_All = Before,
              "flat at every hundredth and after:" & Moved'Image & Differences (Before, Take_All));
   end Test_Many_Navigations;

   --  A document with text and colours, K its mark.
   function Marked (K : Natural) return String is
     ("<p id=k style=""color:rgba(" & Img (K mod 256) & ",1,2,.5);list-style-type:'m-" & Img (K)
      & "';background-image:url(u-" & Img (K) & ".png);content:'c-" & Img (K)
      & "';grid-template-areas:'a" & Img (K) & "'"">k</p>");

   --  What an element of V reads, by id.
   function Style_Of (V : HV.Html_View_Handle; Id : String) return Resolved_Style is
      Found : Boolean;
   begin
      return S : constant Resolved_Style := HVT.Element_Style (V, Id, Found) do
         Assert (Found, "element " & Id & " resolves");
      end return;
   end Style_Of;

   --  Values the application copied out of a document's style: after the
   --  document goes, each reads as none or empty, and after its arena's
   --  number is taken again, as none, empty or the new document's own
   --  value at that index; never what a freed store held.
   procedure Test_Kept_Values is
      V       : constant HV.Html_View_Handle := HV.Create_Handle;
      Kept    : Resolved_Style;
      First   : VA.Arena;
      Reused  : Boolean := False;
      Wrong   : Natural := 0;
      Misread : Natural := 0;
      Before  : All_Counts;
   begin
      Section ("values and text ids kept from a document gone; numbers reused over 1,100 "
               & "navigations with texts and colours");
      Load (V, Marked (0));
      HV.Clear (V);
      Show (V);
      Before := Take_All;
      Load (V, Marked (1));
      First := HVT.Open_Arena (V);
      Kept := Style_Of (V, "k");
      Assert (Kept.Color = RGBA (1, 1, 2, 0.5) and then Text_Of (Kept.List_Style_Type.Marker) = "m-1"
              and then Text_Of (Kept.Background_Image.URI) = "u-1.png"
              and then Text_Of (Kept.Content.Text) = "c-1"
              and then VA.Arena_Of (Kept.Content.Text) = First,
              "the document's text and colour are read, its text its arena's");
      Load (V, Marked (2));
      Assert (Text_Of (Kept.List_Style_Type.Marker) = "" and then Text_Of (Kept.Background_Image.URI) = ""
              and then Text_Of (Kept.Content.Text) = "" and then Text_Of (Kept.Grid_Template_Areas) = "",
              "once the document goes, a kept text id reads as empty");
      Assert (Kept.Color = RGBA (1, 1, 2, 0.5), "a colour copied out is the application's copy");
      for K in 3 .. 1_100 loop
         Load (V, Marked (K));
         if HVT.Open_Arena (V) = First then
            Reused := True;
         end if;
         declare
            S : constant Resolved_Style := Style_Of (V, "k");
            M : constant String := Text_Of (Kept.List_Style_Type.Marker);
            C : constant String := Text_Of (Kept.Content.Text);
         begin
            if S.Color /= RGBA (K mod 256, 1, 2, 0.5)
              or else Text_Of (S.List_Style_Type.Marker) /= "m-" & Img (K)
              or else Text_Of (S.Content.Text) /= "c-" & Img (K)
              or else Text_Of (S.Background_Image.URI) /= "u-" & Img (K) & ".png"
            then
               Wrong := Wrong + 1;
            end if;
            if (M /= "" and then (HVT.Open_Arena (V) /= First or else M /= Text_Of (S.List_Style_Type.Marker)))
              or else (C /= "" and then (HVT.Open_Arena (V) /= First or else C /= Text_Of (S.Content.Text)))
            then
               Misread := Misread + 1;
            end if;
         end;
      end loop;
      Assert (Reused, "the first number is taken again");
      Assert (Wrong = 0, "every navigation reads its own texts and colour:" & Wrong'Image);
      Assert (Misread = 0,
              "a kept text id reads empty, or, under its number taken again, that document's "
              & "own text at its index:" & Misread'Image);
      HV.Clear (V);
      Show (V);
      Assert (Take_All = Before, "the global stores as they were:" & Differences (Before, Take_All));
   end Test_Kept_Values;

   --  Two views' documents hold different text at the same local index.
   procedure Test_Same_Text_Index is
      One, Two : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("two views hold the same local text index for different strings");
      Load (One, Marked (7001));
      Load (Two, Marked (7002));
      declare
         T1 : constant CSS_Text_Id := Style_Of (One, "k").List_Style_Type.Marker;
         T2 : constant CSS_Text_Id := Style_Of (Two, "k").List_Style_Type.Marker;
      begin
         Assert (Natural (T1) mod 2 ** 20 = Natural (T2) mod 2 ** 20
                 and then VA.Arena_Of (T1) /= VA.Arena_Of (T2)
                 and then VA.Arena_Of (T1) = HVT.Open_Arena (One)
                 and then VA.Arena_Of (T2) = HVT.Open_Arena (Two),
                 "the same index in two arenas:" & Natural'Image (Natural (T1) mod 2 ** 20));
         Assert (Text_Of (T1) = "m-7001" and then Text_Of (T2) = "m-7002",
                 "each reads its own string");
      end;
      HV.Clear (One);
      HV.Clear (Two);
   end Test_Same_Text_Index;

   --  A document filling its budget with its media queries' calc() is
   --  refused alone: the global calc() table is untouched, the
   --  application's calc() still parses, and the queries answer alike on
   --  every build, so idle builds lay nothing out again.
   procedure Test_Media_Budget is
      Filler : constant HV.Html_View_Handle := HV.Create_Handle;
      Reader : constant HV.Html_View_Handle := HV.Create_Handle;
      Before : constant All_Counts := Take_All;
      Layouts, Refused : Natural;
      L      : Length_Value;
   begin
      Section ("a document filling its budget with media queries' calc() is refused alone");
      Load (Filler, To_String (Query_Calc (400_000, 20_000, Terms => 60)));
      Assert (HV.Statistics (Filler).Values_Refused > 0
              and then HV.Statistics (Filler).Value_Bytes <= VA.Max_Arena_Bytes,
              "the document is refused past its budget:"
              & HV.Statistics (Filler).Values_Refused'Image
              & HV.Statistics (Filler).Value_Bytes'Image);
      Assert (Take_All = Before, "the global stores, the calc() table among them, as they were:"
              & Differences (Before, Take_All));
      Layouts := HV.Statistics (Filler).Layouts;
      Refused := HV.Statistics (Filler).Values_Refused;
      for K in 1 .. 10 loop
         Adi.Widget.Build_Items (HV."+" (Filler));
      end loop;
      Assert (HV.Statistics (Filler).Layouts = Layouts,
              "ten idle builds lay nothing out again:" & Layouts'Image
              & HV.Statistics (Filler).Layouts'Image);
      Assert (HV.Statistics (Filler).Values_Refused = Refused,
              "and refuse nothing more:" & Refused'Image
              & HV.Statistics (Filler).Values_Refused'Image);
      --  A resize asks the queries again, under the same answers.
      Show (Filler, 401.0);
      Assert (HV.Statistics (Filler).Layouts = Layouts + 1,
              "a resize lays the document out once more, its sheet kept:"
              & HV.Statistics (Filler).Layouts'Image);
      Load (Reader, To_String (Query_Calc (500_000, 20)));
      Assert (HV.Statistics (Reader).Values_Refused = 0
              and then HV.Statistics (Reader).Value_Bytes > 0,
              "a second view's media queries are its own, refusing nothing");
      Assert (Adi.CSS_Calc.Parse ("calc(50% - 3.375px)", L)
              and then VA.Arena_Of (L) = VA.Global,
              "the application's calc() still parses, globally");
      HV.Clear (Filler);
      HV.Clear (Reader);
   end Test_Media_Budget;

   --  The media answers a document's sheet was loaded under are asked
   --  again only for a viewport they were not given for: whatever a query
   --  reads (width, height, aspect ratio, orientation, resolution) moves
   --  the viewport, and a new document or sheet answers afresh. Each
   --  change below must reach the element; idle builds in between change
   --  nothing.
   Media_Sheet : Unbounded_String;

   function Media_Resource (H : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (H);
   begin
      return (if URI = "m.css" then To_String (Media_Sheet) else "");
   end Media_Resource;

   procedure Test_Media_Answers is
      V : constant HV.Html_View_Handle := HV.Create_Handle;

      procedure Size (W, H : Pixel_Type) is
      begin
         Adi.Widget.Set_Geometry (HV."+" (V), (X => 0.0, Y => 0.0, Width => W, Height => H));
         for K in 1 .. 3 loop
            Adi.Widget.Build_Items (HV."+" (V));
         end loop;
      end Size;

      --  Which of rgb(1,0,0), rgb(2,0,0), rgb(3,0,0) the element is; 0 for
      --  another colour.
      function Red return Natural is
        (if Style_Of (V, "m").Color = RGB (1, 0, 0) then 1
         elsif Style_Of (V, "m").Color = RGB (2, 0, 0) then 2
         elsif Style_Of (V, "m").Color = RGB (3, 0, 0) then 3
         else 0);

      procedure Check (Query : String; Off_W, Off_H, On_W, On_H : Pixel_Type) is
      begin
         HV.Set_HTML (V, "<style>#m{color:rgb(1,0,0)}@media " & Query
                         & "{#m{color:rgb(2,0,0)}}</style><p id=m>m</p>");
         Size (Off_W, Off_H);
         Assert (Red = 1, Query & ": does not hold at" & Off_W'Image & Off_H'Image);
         Size (On_W, On_H);
         Assert (Red = 2, Query & ": holds at" & On_W'Image & On_H'Image);
         Size (Off_W, Off_H);
         Assert (Red = 1, Query & ": and no longer, back");
      end Check;
   begin
      Section ("media answers follow every input a query reads");
      Check ("(min-width:500px)", 400.0, 300.0, 600.0, 300.0);
      Check ("(min-width:calc(400px + 1em))", 410.0, 300.0, 430.0, 300.0);
      Check ("(min-height:500px)", 400.0, 300.0, 400.0, 700.0);
      Check ("(orientation:portrait)", 700.0, 300.0, 300.0, 700.0);
      Check ("(min-aspect-ratio:2/1)", 500.0, 400.0, 900.0, 400.0);

      --  Resolution: the content scale.
      HV.Set_HTML (V, "<style>#m{color:rgb(1,0,0)}@media (min-resolution:2dppx)"
                      & "{#m{color:rgb(2,0,0)}}</style><p id=m>m</p>");
      Size (400.0, 300.0);
      Assert (Red = 1, "resolution: 1dppx");
      HV.Set_Content_Scale (V, 2.0);
      Size (400.0, 300.0);
      Assert (Red = 2, "resolution: 2dppx once the content scale is 2");
      HV.Set_Content_Scale (V, 1.0);
      Size (400.0, 300.0);
      Assert (Red = 1, "resolution: 1dppx again");

      --  The view's own padding narrows its content box.
      HV.Set_HTML (V, "<style>#m{color:rgb(1,0,0)}@media (min-width:500px)"
                      & "{#m{color:rgb(2,0,0)}}</style><p id=m>m</p>");
      Size (600.0, 300.0);
      Assert (Red = 2, "padding: none, the query holds");
      Adi.Widget.Set_Part_Style
        (HV."+" (V), Adi.Widget.Main_Part,
         From (Style_Rules'(Padding => Set (CSS_Box (Px (0), Px (100))), others => <>)).Build);
      Size (600.0, 300.0);
      Assert (Red = 1, "padding: the view's own padding leaves 400px, the query fails");
      Adi.Widget.Set_Part_Style (HV."+" (V), Adi.Widget.Main_Part, Empty_Widget_Style);
      Size (600.0, 300.0);
      Assert (Red = 2, "padding: gone, the query holds again");

      --  A new document at the same viewport.
      HV.Set_HTML (V, "<style>#m{color:rgb(1,0,0)}@media (max-width:500px)"
                      & "{#m{color:rgb(2,0,0)}}</style><p id=m>m</p>");
      Size (600.0, 300.0);
      Assert (Red = 1, "a new document at the same viewport answers its own queries");

      --  The default sheet replaced.
      HV.Set_HTML (V, "<p id=m>m</p>");
      HV.Set_Default_Stylesheet_String (V, "@media (min-width:100px){#m{color:rgb(3,0,0)}}");
      Size (600.0, 300.0);
      Assert (Red = 3, "a default sheet's query holds");
      HV.Set_Default_Stylesheet_String (V, "@media (min-width:5000px){#m{color:rgb(3,0,0)}}");
      Size (600.0, 300.0);
      Assert (Red = 0, "and a replaced one answers afresh");
      HV.Set_Default_Stylesheet_String (V, "");

      --  A sheet through the resource callback.
      Media_Sheet := To_Unbounded_String ("#m{color:rgb(1,0,0)}@media (min-width:500px)"
                                          & "{#m{color:rgb(2,0,0)}}");
      HV.Set_On_Load_Resource (V, Media_Resource'Unrestricted_Access);
      HV.Set_HTML (V, "<link rel=stylesheet href=m.css><p id=m>m</p>");
      Size (400.0, 300.0);
      Assert (Red = 1, "a fetched sheet's query fails at 400px");
      Size (600.0, 300.0);
      Assert (Red = 2, "and holds at 600px");
      HV.Set_On_Load_Resource (V, null);
      HV.Clear (V);
   end Test_Media_Answers;

   --  A document at its budget from text alone, and from colours alone,
   --  is refused alone: a second view and the application go on.
   procedure Test_Budget_Of_Kind (Text : Boolean) is
      Filler : constant HV.Html_View_Handle := HV.Create_Handle;
      Reader : constant HV.Html_View_Handle := HV.Create_Handle;
      Sheet  : Unbounded_String := To_Unbounded_String ("<style>#t{color:rgba(5,6,7,.5);list-style-type:'first'}");
      Pad    : constant String (1 .. 4_000) := [others => 'x'];
      --  Past the 64 MiB budget: a text charged twice its length and 150
      --  bytes, a colour its size and 150 bytes, seven to a rule.
      Count  : constant Natural := (if Text then 9_000 else 62_000);

      function Colour (K : Natural) return String is
        ("rgba(" & Img (K mod 256) & "," & Img (K / 256 mod 256) & "," & Img (K / 65_536) & ",.5)");
      Before : All_Counts;
   begin
      Section ("a document at its budget from " & (if Text then "text" else "colours")
               & " alone is refused alone");
      for K in 1 .. Count loop
         if Text then
            Append (Sheet, ".t" & Img (K) & "{list-style-type:'" & Pad & Img (K) & "'}");
         else
            Append (Sheet, ".c" & Img (K) & "{color:" & Colour (7 * K) & ";background-color:"
                    & Colour (7 * K + 1) & ";outline-color:" & Colour (7 * K + 2)
                    & ";border-top-color:" & Colour (7 * K + 3)
                    & ";border-right-color:" & Colour (7 * K + 4)
                    & ";border-bottom-color:" & Colour (7 * K + 5)
                    & ";border-left-color:" & Colour (7 * K + 6) & "}");
         end if;
      end loop;
      --  Past the budget: a rule naming a value of the kind not held,
      --  after one that names held ones. A text longer than any refused,
      --  so that no gap the budget left fits it.
      Append (Sheet, (if Text then "#t{list-style-type:'" & Pad & "past the budget'}"
                      else "#t{color:rgba(250,251,252,.25)}")
              & "</style><p id=t>t</p>");
      Before := Take_All;
      Load (Filler, To_String (Sheet));
      declare
         S : constant Resolved_Style := Style_Of (Filler, "t");
      begin
         Assert (HV.Statistics (Filler).Values_Refused > 0
                 and then HV.Statistics (Filler).Value_Bytes <= VA.Max_Arena_Bytes,
                 "the document is refused past its budget:"
                 & HV.Statistics (Filler).Values_Refused'Image
                 & HV.Statistics (Filler).Value_Bytes'Image);
         Assert (S.Color = RGBA (5, 6, 7, 0.5) and then Text_Of (S.List_Style_Type.Marker) = "first",
                 "a declaration naming a refused value is dropped: the rule before it stands");
      end;
      Assert (Take_All = Before, "the global stores take none of it:" & Differences (Before, Take_All));
      Load (Reader, Marked (9_999));
      declare
         S : constant Resolved_Style := Style_Of (Reader, "k");
      begin
         Assert (S.Color = RGBA (9_999 mod 256, 1, 2, 0.5) and then Text_Of (S.List_Style_Type.Marker) = "m-9999"
                 and then HV.Statistics (Reader).Values_Refused = 0,
                 "a second view keeps interning, refusing nothing");
      end;
      declare
         T : constant CSS_Text_Id := Intern_Text ("the application's " & (if Text then "t" else "c"));
         R : constant Value_Ref := Intern (RGBA (201, 202, 203, 0.5));
      begin
         Assert (T /= No_CSS_Text and then VA.Arena_Of (T) = VA.Global
                 and then VA.Arena_Of (R) = VA.Global and then Color_Of (R) = RGBA (201, 202, 203, 0.5),
                 "and the application, in the global stores");
      end;
      HV.Clear (Filler);
      HV.Clear (Reader);
   end Test_Budget_Of_Kind;

   ---------------------------------------------------------------------
   --  Resolved styles in the document's region
   ---------------------------------------------------------------------

   --  Count paragraphs from Seed, each its own colour and background.
   function Colours (Seed, Count : Natural) return Unbounded_String is
      S : Unbounded_String := To_Unbounded_String ("<!DOCTYPE html><body>");
   begin
      for K in Seed .. Seed + Count - 1 loop
         Append (S, "<p style=""color:rgb(" & Img (K mod 256) & "," & Img (K / 256 mod 256)
                 & ",7);background-color:rgb(1," & Img (K mod 256) & ","
                 & Img (K / 256 mod 256) & ")"">p</p>");
      end loop;
      Append (S, "</body>");
      return S;
   end Colours;

   --  The items of V naming a style of their own: how many, and how many
   --  of them read their style from the region of V's document.
   procedure Own_Items (V : HV.Html_View_Handle; Count, In_Region : out Natural) is
      A : constant VA.Arena := HVT.Open_Arena (V);
   begin
      Count := 0;
      In_Region := 0;
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         declare
            H : constant RS.Resolved_Handle := Adi.Widget.Get_Item (HV."+" (V), K).Style_Override;
         begin
            if Adi.Widget.Get_Item (HV."+" (V), K).Has_Style_Override and then H /= RS.Default_Handle then
               Count := Count + 1;
               if RT.Index_Of (H) >= 2 ** 30
                 and then (RT.Index_Of (H) - 2 ** 30) / 2 ** 20 = Natural (A)
                 and then RS.Is_Held (H)
               then
                  In_Region := In_Region + 1;
               end if;
            end if;
         end;
      end loop;
   end Own_Items;

   --  Past the store's cap a document of more distinct styles than the
   --  cap no longer makes every frame clear the store and lay the
   --  document out again: its styles are its region's.
   procedure Test_No_Frame_Loop is
      Box   : constant Adi.Widget.Box.Box_Handle := Adi.Widget.Box.Create_Handle;
      B     : constant Adi.Widget.Widget_Handle := Adi.Widget.Box."+" (Box);
      Mark  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("m");
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Cap   : constant := 64;
      Gen   : Natural;
      Count, In_Region : Natural;
   begin
      Section ("a document past the store's cap: no clear and no layout each frame");
      if not RT.Cap_Lowers then
         Put_Line ("  skipped: the store's cap is lowered in development builds alone");
         return;
      end if;
      Adi.Widget.Add_Child (B, Adi.Widget.Label."+" (Mark));
      Adi.Widget.Add_Child (B, HV."+" (V));
      Adi.Widget.Set_Geometry (B, (0.0, 0.0, 1024.0, 768.0));
      Adi.Widget.Set_Geometry (HV."+" (V), (0.0, 0.0, 1024.0, 700.0));
      Adi.Widget.Set_Geometry (Adi.Widget.Label."+" (Mark), (0.0, 700.0, 100.0, 20.0));
      RT.Set_Entry_Cap (Cap);
      HV.Set_HTML (V, To_String (Colours (0, 200)));
      --  The first frames clear what earlier tests left in the store.
      Adi.Widget.Update (B);
      Adi.Widget.Update (B);
      Gen := RS.Generation;
      Assert (HV.Statistics (V).Layouts = 1, "the document is laid out once:"
              & HV.Statistics (V).Layouts'Image);
      for Frame in 1 .. 10 loop
         Adi.Widget.Mark_Render_Dirty (Adi.Widget.Label."+" (Mark));
         Adi.Widget.Update (B);
      end loop;
      Assert (RS.Generation = Gen, "ten frames, something dirty in each, clear nothing");
      Assert (HV.Statistics (V).Layouts = 1, "and lay the document out no more:"
              & HV.Statistics (V).Layouts'Image);
      Assert (RS.Entry_Count < Cap, "the store holds the application's styles alone:"
              & RS.Entry_Count'Image);
      Own_Items (V, Count, In_Region);
      Assert (Count > 0 and then In_Region = Count
              and then HV.Statistics (V).Resolved_Entries >= 200,
              "the document's styles are its region's:" & Count'Image & In_Region'Image
              & HV.Statistics (V).Resolved_Entries'Image);
      RT.Set_Entry_Cap (RT.Default_Entry_Cap);
      HV.Clear (V);
   end Test_No_Frame_Loop;

   --  A view destroyed with a document of thousands of distinct styles
   --  gives them all back: the store holds what it held before.
   procedure Test_Destroyed_View is
      Held    : constant Natural := RS.Entry_Count;
      Bytes   : constant Natural := RS.Entry_Bytes;
      Regions : constant Natural := RT.All_Region_Entries;
      Region_Bytes : constant Natural := RT.All_Region_Bytes;
      Before  : constant Region_Mark := Mark;
   begin
      Section ("a view destroyed gives its document's resolved styles back");
      declare
         V : constant HV.Html_View_Handle := HV.Create_Handle;
         W : Adi.Widget.Widget_Handle := HV."+" (V);
      begin
         Load (V, To_String (Colours (1_000, 3_000)));
         Assert (HV.Statistics (V).Resolved_Entries >= 3_000
                 and then RT.All_Region_Entries = Regions + HV.Statistics (V).Resolved_Entries
                 and then RT.All_Region_Bytes = Region_Bytes + HV.Statistics (V).Resolved_Bytes,
                 "the document's region holds its styles:"
                 & HV.Statistics (V).Resolved_Entries'Image);
         Assert (RS.Entry_Count = Held, "and the store none of them");
         Adi.Widget.Destroy (W);
      end;
      Assert (RS.Entry_Count = Held and then RS.Entry_Bytes = Bytes,
              "destroyed, the store holds what it held:" & RS.Entry_Bytes'Image & Bytes'Image);
      Assert (RT.All_Region_Entries = Regions and then RT.All_Region_Bytes = Region_Bytes,
              "and the region is gone");
      Assert (Freed_To (Before), "freed with its blocks:" & Image (Before) & " /" & Image (Mark));
   end Test_Destroyed_View;

   --  Two views: each document's styles in its own region, and one
   --  document filling its budget with them refuses its own alone.
   procedure Test_Two_Regions is
      Big   : constant HV.Html_View_Handle := HV.Create_Handle;
      Small : constant HV.Html_View_Handle := HV.Create_Handle;
      Twin  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("t");
      Count, In_Region : Natural;
      Held  : Natural;
      Before : constant Region_Mark := Mark;
      Paragraphs : constant := 40_000;
   begin
      Section ("two views, one of them at its budget");
      Load (Small, To_String (Colours (50_000, 40)));
      Own_Items (Small, Count, In_Region);
      Assert (Count >= 40 and then In_Region = Count, "a view's items read its region");
      Held := RS.Entry_Count;
      --  Two styles a paragraph, each charged about a kilobyte: past the
      --  64 MiB budget.
      Load (Big, To_String (Colours (60_000, Paragraphs)));
      Assert (HV.Statistics (Big).Values_Refused > 0
              and then HV.Statistics (Big).Value_Bytes <= VA.Max_Arena_Bytes,
              "the document filling its budget is refused past it:"
              & HV.Statistics (Big).Values_Refused'Image
              & HV.Statistics (Big).Resolved_Entries'Image);
      Own_Items (Big, Count, In_Region);
      Assert (In_Region > 0 and then In_Region < 2 * Paragraphs,
              "its items read its region up to the budget:" & In_Region'Image);
      Assert (RS.Entry_Count = Held, "the store takes none of its styles");
      Show (Small, 500.0);
      Own_Items (Small, Count, In_Region);
      Assert (Count >= 40 and then In_Region = Count
              and then HV.Statistics (Small).Values_Refused = 0,
              "the other view lays out again into its own region, refusing nothing");
      Adi.Widget.Set_Part_Style
        (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part,
         From (Style_Rules'(Color => Set (RGB (91, 92, 93)), others => <>)).Build);
      Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle
                        (Adi.Widget.Label."+" (Twin), Adi.Widget.Main_Part)).Color
                = RGB (91, 92, 93),
              "and the application's styles resolve in the store");
      HV.Clear (Big);
      HV.Clear (Small);
      Assert (Freed_To (Before), "cleared, both regions are freed, the full one too:"
              & Image (Before) & " /" & Image (Mark));
   end Test_Two_Regions;

   --  With every arena number taken a document has no arena, and its
   --  styles go to the store, as everything else of it goes global.
   procedure Test_Numbers_Taken is
      V     : constant HV.Html_View_Handle := HV.Create_Handle;
      Taken : array (1 .. VA.Max_Live_Arenas) of VA.Arena := [others => VA.Global];
      Held  : constant Natural := RS.Entry_Count;
      Count, In_Region : Natural;
      Right : Boolean := True;
   begin
      Section ("every arena number taken: a document's styles go to the store");
      for T of Taken loop
         T := VA.Open;
         exit when T = VA.Global;
      end loop;
      Load (V, To_String (Colours (70_000, 30)));
      Assert (HVT.Open_Arena (V) = VA.Global, "the document has no arena");
      Assert (HV.Statistics (V).Resolved_Entries = 0 and then RS.Entry_Count > Held,
              "its styles are the store's");
      Own_Items (V, Count, In_Region);
      for K in 1 .. Adi.Widget.Item_Count (HV."+" (V)) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (HV."+" (V), K);
         begin
            if It.Has_Style_Override and then not RS.Is_Held (It.Style_Override) then
               Right := False;
            end if;
         end;
      end loop;
      Assert (Count >= 30 and then In_Region = 0 and then Right,
              "and its items read them:" & Count'Image);
      for T of Taken loop
         VA.Release (T);
      end loop;
      HV.Clear (V);
   end Test_Numbers_Taken;

   --  The two development checks on the scope: a widget's style
   --  resolved inside a document's write scope, and a style naming an
   --  arena's value interned into the store outside it, each raise.
   procedure Test_Scope_Checks is
      A     : VA.Arena := VA.Open;
      Saved : VA.Arena;
      Label : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("s");
      Local : Resolved_Style;
      Raised : Boolean;
      H     : RS.Resolved_Handle;
   begin
      Section ("the development checks on the write scope");
      if not Adi.Build_Profile.Is_Development then
         Put_Line ("  skipped: the scope checks are in development builds alone");
         VA.Release (A);
         return;
      end if;
      Adi.Widget.Set_Part_Style
        (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part,
         From (Style_Rules'(Color => Set (RGB (31, 32, 33)), others => <>)).Build);

      Raised := False;
      VA.Enter (A, Saved);
      begin
         H := Adi.Widget.Get_Resolved_Part_Handle
           (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part);
      exception
         when Program_Error =>
            Raised := True;
      end;
      VA.Leave (Saved);
      Assert (Raised, "a widget's style resolved inside a document's scope raises");
      Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle
                        (Adi.Widget.Label."+" (Label), Adi.Widget.Main_Part)).Color
                = RGB (31, 32, 33),
              "and resolves outside it");

      Local := VA.Resolve (VA.Declaration_Slots ("width", "calc(50% - 3px)", A), A);
      Assert (VA.Arena_Of (Local.Width.Size) = A, "a style naming the arena's calc()");
      Raised := False;
      begin
         H := RS.Intern (Local);
      exception
         when Program_Error =>
            Raised := True;
      end;
      Assert (Raised, "the store refuses it outside the arena's scope");
      declare
         Spaced : constant Rule_Slots := VA.Declaration_Slots ("border-spacing", "3px 5px", A);
      begin
         Assert (VA.Names_Arena (Spaced), "a rule set names the arena's border-spacing");
         Raised := False;
         H := RS.Intern (VA.Resolve (Spaced, A));
      exception
         when Program_Error =>
            Raised := True;
      end;
      Assert (Raised, "and the store refuses a style of it");
      VA.Enter (A, Saved);
      H := RS.Intern (Local);
      VA.Leave (Saved);
      Assert (RS.Is_Held (H) and then RT.Index_Of (H) >= 2 ** 30,
              "inside it, it goes to the arena's region");
      VA.Release (A);
   end Test_Scope_Checks;

   --  An application callback runs outside the document's scope.
   Called    : Natural := 0;
   Made      : Background_Image_Value;
   Fetched   : Background_Image_Value;
   Made_Text : Unbounded_String;

   function Make_Gradient (Angle : Float) return Background_Image_Value is
      Stops : Gradient_Stop_Array;
   begin
      Stops (1) := Gradient_Stop_Auto (RGB (77, 78, 79));
      Stops (2) := Gradient_Stop_Auto (RGB (79, 78, 77));
      return Linear_Gradient (Angle, Stops, 2);
   end Make_Gradient;

   function On_Asset
     (H : HV.Html_View_Handle; URI : String) return Adi.Image.Image_Handle
   is
      pragma Unreferenced (H, URI);
   begin
      Called := Called + 1;
      Made := Make_Gradient (Float (Called));
      return Adi.Image.Null_Image_Handle;
   end On_Asset;

   function On_Resource (H : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (H);
   begin
      Made_Text := To_Unbounded_String (URI);
      Fetched := Make_Gradient (200.0);
      return "p{color:red}";
   end On_Resource;

   --  An asset callback restyling the view while its document is laid
   --  out: a layout run again for bidi then resolves the view's text part
   --  afresh, outside the document's scope.
   Restyled_View : HV.Html_View_Handle;
   Restyles      : Natural := 0;

   function Restyle (H : HV.Html_View_Handle; URI : String) return HV.Asset_Result is
      pragma Unreferenced (H, URI);
   begin
      Restyles := Restyles + 1;
      if Restyles = 1 then
         Adi.Widget.Set_Part_Style
           (HV."+" (Restyled_View), Adi.Widget.Text_Part,
            From (Style_Rules'(Color => Set (RGB (61, 62, 63)), others => <>)).Build);
      end if;
      return (State => HV.Pending);
   end Restyle;

   procedure Test_Restyled_In_Callback is
      V : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("the view restyled by a callback during its layout resolves outside the scope");
      Restyled_View := V;
      HV.Set_On_Load_Asset_Result (V, Restyle'Unrestricted_Access);
      Load (V, "<img src=a.png><p style=""direction:rtl"">abc</p>");
      Assert (Restyles > 0, "the callback ran:" & Restyles'Image);
      Assert (HV."=" (HV.Last_Failure (V).Stage, HV.No_Failure), "the document did not fail");
      Assert (RS.Ref (Adi.Widget.Get_Resolved_Part_Handle (HV."+" (V), Adi.Widget.Text_Part)).Color
                = RGB (61, 62, 63), "the view's text part reads its new style");
      HV.Clear (V);
   end Test_Restyled_In_Callback;

   procedure Test_Callbacks is
      V : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("application callbacks run outside any scope");
      HV.Set_On_Load_Asset (V, On_Asset'Unrestricted_Access);
      HV.Set_On_Load_Resource (V, On_Resource'Unrestricted_Access);
      Load (V, "<link rel=stylesheet href=s.css><style>p{width:calc(40% - 1px)}</style>"
               & "<p>p</p><img src=a.png>");
      Assert (Length (Made_Text) > 0 and then Fetched.Kind = Linear_Gradient_Image
              and then VA.Arena_Of (Fetched.Gradient) = VA.Global,
              "a gradient made in the resource callback is global");
      Assert (Called > 0 and then Made.Kind = Linear_Gradient_Image
              and then VA.Arena_Of (Made.Gradient) = VA.Global,
              "a gradient made in the asset callback is global");
      Assert (VA.Target = VA.Global, "the scope is global after the view's work");
   end Test_Callbacks;

begin
   Start_Suite ("Document Values Test");
   Test_Tag_Defaults;
   Test_Own_Styles;
   Test_Every_Store;
   Test_Navigations;
   Test_Release;
   Test_Same_Index;
   Test_Same_Text_Index;
   Test_Stale;
   Test_Reuse;
   Test_Kept_Values;
   Test_Many_Navigations;
   Test_Callbacks;
   Test_Restyled_In_Callback;
   Test_No_Frame_Loop;
   Test_Destroyed_View;
   Test_Two_Regions;
   Test_Numbers_Taken;
   Test_Scope_Checks;
   Test_Budget;
   Test_Media_Budget;
   Test_Media_Answers;
   Test_Budget_Of_Kind (Text => True);
   Test_Budget_Of_Kind (Text => False);
   Test_Refusal_Work;
   Finish;
end Document_Values_Test;
