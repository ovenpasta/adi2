--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Text_IO; use Ada.Text_IO;
with Adi.CSS_Parser;
with Adi.CSS_Source;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Widget; use Adi.Widget;
with Adi.Widget.Box; use Adi.Widget.Box;
with Adi.Widget_Styles; use Adi.Widget_Styles;
with Flat_Values_Styles;
with Test_Support; use Test_Support;

procedure Style_Flat_Values_Test is

   use type Opt_Bg_Image.Optional;
   use type Opt_Font.Optional;
   use type Opt_List_Style_Type.Optional;
   use type Opt_List_Style_Image.Optional;

   ---------------------------------------------------------------------
   --  Finalization
   ---------------------------------------------------------------------

   --  GNAT answers 'Finalization_Size with zero for a type needing no
   --  finalization.
   procedure Test_Finalization is
   begin
      Section ("style values need no finalization");

      Assert (Font_Family_Value'Finalization_Size = 0,
              "Font_Family_Value is flat");
      Assert (Background_Image_Value'Finalization_Size = 0,
              "Background_Image_Value is flat");
      Assert (List_Style_Type_Value'Finalization_Size = 0,
              "List_Style_Type_Value is flat");
      Assert (List_Style_Image_Value'Finalization_Size = 0,
              "List_Style_Image_Value is flat");

      Assert (Style_Rules'Finalization_Size = 0,
              "Style_Rules is flat");
      Assert (Resolved_Style'Finalization_Size = 0,
              "Resolved_Style is flat");
      Assert (State_Rule'Finalization_Size = 0,
              "State_Rule is flat");
      Assert (Widget_Style'Finalization_Size = 0,
              "Widget_Style is flat");
      Assert (Part_Style'Finalization_Size = 0,
              "Part_Style is flat");
      Assert (Part_Style_Array'Finalization_Size = 0,
              "Part_Style_Array is flat");
      Assert (Style_Definition'Finalization_Size = 0,
              "Style_Definition is flat");
      Assert (Adi.CSS_Parser.Stylesheet_Metadata'Finalization_Size = 0,
              "Stylesheet_Metadata is flat");
   end Test_Finalization;

   ---------------------------------------------------------------------
   --  Sizes
   ---------------------------------------------------------------------

   procedure Report_Sizes is
      procedure Row (Name : String; Object_Bits, Max_SE : Natural) is
         Bytes : constant String := Natural'Image (Object_Bits / 8);
         Pad   : constant String := [1 .. 28 - Name'Length => ' '];
      begin
         Put_Line ("      " & Name & Pad & Bytes & Natural'Image (Max_SE));
      end Row;
   begin
      Section ("size chain, bytes: 'Object_Size/8 and 'Max_Size_In_SE");

      Row ("Background_Image_Value",
           Background_Image_Value'Object_Size,
           Background_Image_Value'Max_Size_In_Storage_Elements);
      Row ("Font_Family_Value",
           Font_Family_Value'Object_Size,
           Font_Family_Value'Max_Size_In_Storage_Elements);
      Row ("List_Style_Type_Value",
           List_Style_Type_Value'Object_Size,
           List_Style_Type_Value'Max_Size_In_Storage_Elements);
      Row ("List_Style_Image_Value",
           List_Style_Image_Value'Object_Size,
           List_Style_Image_Value'Max_Size_In_Storage_Elements);
      Row ("Style_Rules",
           Style_Rules'Object_Size,
           Style_Rules'Max_Size_In_Storage_Elements);
      Row ("State_Rule",
           State_Rule'Object_Size,
           State_Rule'Max_Size_In_Storage_Elements);
      Row ("Widget_Style",
           Widget_Style'Object_Size,
           Widget_Style'Max_Size_In_Storage_Elements);
      Row ("Part_Style",
           Part_Style'Object_Size,
           Part_Style'Max_Size_In_Storage_Elements);
      Row ("Part_Style_Array",
           Part_Style_Array'Object_Size,
           Part_Style_Array'Max_Size_In_Storage_Elements);
      Row ("Stylesheet_Metadata",
           Adi.CSS_Parser.Stylesheet_Metadata'Object_Size,
           Adi.CSS_Parser.Stylesheet_Metadata'Max_Size_In_Storage_Elements);
      Row ("Style_Definition",
           Style_Definition'Object_Size,
           Style_Definition'Max_Size_In_Storage_Elements);
      Row ("Resolved_Style",
           Resolved_Style'Object_Size,
           Resolved_Style'Max_Size_In_Storage_Elements);
   end Report_Sizes;

   ---------------------------------------------------------------------
   --  Text bounds
   ---------------------------------------------------------------------

   --  The two lengths bracket Adi.CSS_Styles.Max_CSS_Text_Length.
   Quote : constant Character := '"';
   Ordinary : constant String (1 .. 60) := [others => 'a'];
   Over_Long : constant String (1 .. 8192) := [others => 'b'];

   --  The limit itself, and one character past it.
   At_Limit : constant String (1 .. Max_CSS_Text_Length) := [others => 'c'];
   Past_Limit : constant String (1 .. Max_CSS_Text_Length + 1) :=
     [others => 'd'];

   procedure Test_Text_Bounds is
   begin
      Section ("text a style value carries");

      Assert (Background_Image_URL (Ordinary).Kind = Url_Image,
              "an ordinary path names an image");
      Assert (List_Image (Ordinary).Kind = List_Image_URL,
              "an ordinary path names a list marker image");

      Assert (Background_Image_URL (Ordinary)
                = Background_Image_URL (Ordinary),
              "one path gives one background-image value");
      Assert (Background_Image_URL (Ordinary)
                /= Background_Image_URL (Ordinary & "x"),
              "two paths give two background-image values");
      Assert (List_String ("-> ") = List_String ("-> "),
              "one marker string gives one list-style-type value");
      Assert (List_String ("-> ") /= List_String ("* "),
              "two marker strings give two list-style-type values");

      Assert (Background_Image_URL (Over_Long).Kind = No_Image,
              "a path past the limit names no image");
      Assert (List_Image (Over_Long).Kind = List_Image_None,
              "a path past the limit names no list marker image");
      Assert (List_String (Over_Long) = List_String (""),
              "a marker string past the limit reads as the empty one");
      Assert (not Opt_Font.Is_Specified (Set_Font_Family (Over_Long)),
              "a family list past the limit leaves font-family unset, as "
              & "the parser leaves the declaration out");

      Assert (Background_Image_URL ("").Kind = No_Image,
              "an empty path names no image");
      Assert (List_Image ("").Kind = List_Image_None,
              "an empty path names no list marker image");

      Assert (Background_Image_URL (At_Limit).Kind = Url_Image,
              "a path of exactly the limit names an image");
      Assert (Background_Image_URL (Past_Limit).Kind = No_Image,
              "a path one character past the limit names no image");
      Assert (List_Image (At_Limit).Kind = List_Image_URL,
              "a marker path of exactly the limit names an image");
      Assert (List_Image (Past_Limit).Kind = List_Image_None,
              "a marker path one character past the limit names no image");
      Assert (List_String (At_Limit) /= List_String (""),
              "a marker of exactly the limit reads as itself");
      Assert (List_String (Past_Limit) = List_String (""),
              "a marker one character past the limit reads as the empty one");
      Assert (Set_Font_Family (At_Limit) /= Set_Font_Family (""),
              "a family list of exactly the limit reads as itself");
      Assert (not Opt_Font.Is_Specified (Set_Font_Family (Past_Limit)),
              "a family list one character past the limit leaves "
              & "font-family unset");

      --  The Optional-returning helpers for the other three carry the
      --  same rule, which the bare value constructors above cannot
      --  express.
      Assert (Opt_Bg_Image.Is_Specified (Set_Bg_Image (At_Limit))
                and then not Opt_Bg_Image.Is_Specified
                               (Set_Bg_Image (Past_Limit)),
              "background-image is set at the limit and unset past it");
      Assert (Opt_List_Style_Image.Is_Specified (Set_List_Image (At_Limit))
                and then not Opt_List_Style_Image.Is_Specified
                               (Set_List_Image (Past_Limit)),
              "list-style-image is set at the limit and unset past it");
      Assert (Opt_List_Style_Type.Is_Specified (Set_List_Type (At_Limit))
                and then not Opt_List_Style_Type.Is_Specified
                               (Set_List_Type (Past_Limit)),
              "list-style-type is set at the limit and unset past it");
      Assert (not Opt_Bg_Image.Is_Specified (Set_Bg_Image ("")),
              "and an empty URL leaves background-image unset, as an "
              & "empty url() does");
   end Test_Text_Bounds;

   procedure Test_Parser_Drops_Over_Long is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;
      CSS   : constant String :=
        ".over { background-image: url(" & Over_Long & ");"
        & " list-style-image: url(" & Over_Long & ");"
        & " list-style-type: " & Quote & Over_Long & Quote & ";"
        & " font-family: " & Over_Long & "; }" & ASCII.LF
        & ".fits { background-image: url(" & Ordinary & ");"
        & " list-style-image: url(" & Ordinary & ");"
        & " list-style-type: " & Quote & Ordinary & Quote & ";"
        & " font-family: " & Ordinary & "; }" & ASCII.LF
        & ".edge { background-image: url(" & At_Limit & ");"
        & " font-family: " & At_Limit & "; }" & ASCII.LF
        & ".past { background-image: url(" & Past_Limit & ");"
        & " font-family: " & Past_Limit & "; }" & ASCII.LF;

      function Base (Class : String) return Style_Rules is
        (Rules_Of
           (Definition (Adi.CSS_Parser.Styles_For_Class (Sheet, Class)
                          (Main_Part).Style).Base));
   begin
      Section ("the parser drops text past the limit");

      Adi.CSS_Parser.Load_String (Sheet, CSS, OK);
      Assert (OK, "the probe stylesheet should parse");
      if not OK then
         return;
      end if;

      Assert (not Opt_Bg_Image.Is_Specified (Base ("over").Background_Image),
              "an over-long background-image url leaves the property unset");
      Assert (not Opt_List_Style_Image.Is_Specified
                (Base ("over").List_Style_Image),
              "an over-long list-style-image url leaves the property unset");
      Assert (not Opt_List_Style_Type.Is_Specified
                (Base ("over").List_Style_Type),
              "an over-long list-style-type marker leaves the property unset");
      Assert (not Opt_Font.Is_Specified (Base ("over").Font_Family),
              "an over-long font-family list leaves the property unset");

      Assert (Opt_Bg_Image.Is_Specified (Base ("fits").Background_Image),
              "a background-image url within the limit is kept");
      Assert (Opt_List_Style_Image.Is_Specified
                (Base ("fits").List_Style_Image),
              "a list-style-image url within the limit is kept");
      Assert (Opt_List_Style_Type.Is_Specified (Base ("fits").List_Style_Type),
              "a list-style-type marker within the limit is kept");
      Assert (Opt_Font.Is_Specified (Base ("fits").Font_Family),
              "a font-family list within the limit is kept");

      Assert (Opt_Bg_Image.Is_Specified (Base ("edge").Background_Image),
              "a background-image url of exactly the limit is kept");
      Assert (Opt_Font.Is_Specified (Base ("edge").Font_Family),
              "a font-family list of exactly the limit is kept");
      Assert (not Opt_Bg_Image.Is_Specified (Base ("past").Background_Image),
              "a background-image url one past the limit is dropped");
      Assert (not Opt_Font.Is_Specified (Base ("past").Font_Family),
              "a font-family list one past the limit is dropped");
   end Test_Parser_Drops_Over_Long;

   ---------------------------------------------------------------------
   --  Both pipelines
   ---------------------------------------------------------------------

   Corpus_Path : constant String := "tests/css/flat_values.css";

   procedure Test_Pipeline_Agreement is
      Sheet : Adi.CSS_Parser.Stylesheet;
      OK    : Boolean := False;

      --  The generated sheet composes a chain per selector-and-part, so
      --  its rule sets are read back through the style the chain built,
      --  as the parsed sheet's are.
      function Base_Of (S : Widget_Style) return Style_Rules is
        (Rules_Of (Definition (S).Base));

      function Hover_Of (S : Widget_Style) return Style_Rules is
         WS : constant Style_Definition := Definition (S);
      begin
         for I in 1 .. WS.Rule_Count loop
            if Matches (WS.Rules (I).Selector,
                        Single_State (State_Hovered))
            then
               return Rules_Of (WS.Rules (I).Style);
            end if;
         end loop;
         Assert (False, "the generated style carries a hover rule");
         return Empty_Style;
      end Hover_Of;

      function Parsed_Base (Class : String) return Style_Rules is
         Styles : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet, Class);
      begin
         return Rules_Of (Definition (Styles (Main_Part).Style).Base);
      end Parsed_Base;

      function Parsed_Hover (Class : String) return Style_Rules is
         Styles : constant Part_Style_Array :=
           Adi.CSS_Parser.Styles_For_Class (Sheet, Class);
         WS     : constant Style_Definition :=
           Definition (Styles (Main_Part).Style);
      begin
         for I in 1 .. WS.Rule_Count loop
            if Matches (WS.Rules (I).Selector,
                        Single_State (State_Hovered))
            then
               return Rules_Of (WS.Rules (I).Style);
            end if;
         end loop;
         return Empty_Style;
      end Parsed_Hover;

      procedure Compare (Label : String; G, P : Style_Rules) is
      begin
         Assert (G.Background_Image = P.Background_Image,
                 Label & ": background-image agrees between the pipelines");
         Assert (G.Font_Family = P.Font_Family,
                 Label & ": font-family agrees between the pipelines");
         Assert (G.List_Style_Type = P.List_Style_Type,
                 Label & ": list-style-type agrees between the pipelines");
         Assert (G.List_Style_Image = P.List_Style_Image,
                 Label & ": list-style-image agrees between the pipelines");
      end Compare;

      --  Agreement alone would pass with both pipelines wrong alike.
      procedure Expect_Parsed is
         Bg   : constant Style_Rules := Parsed_Base ("flat-bg");
         Grad : constant Style_Rules := Parsed_Base ("flat-grad");
         Lst  : constant Style_Rules := Parsed_Base ("flat-list");
         Hov  : constant Style_Rules := Parsed_Hover ("flat-list");
         Cmt  : constant Style_Rules := Parsed_Base ("flat-comment");
         Cmt_Bg   : constant Background_Image_Value :=
           Opt_Bg_Image.Resolve (Cmt.Background_Image);
         Cmt_Type : constant List_Style_Type_Value :=
           Opt_List_Style_Type.Resolve (Cmt.List_Style_Type);
         Cmt_Img  : constant List_Style_Image_Value :=
           Opt_List_Style_Image.Resolve (Cmt.List_Style_Image);
         Cmt_Font : constant Font_Family_Value :=
           Opt_Font.Resolve (Cmt.Font_Family);
      begin
         Assert (Opt_Bg_Image.Resolve (Bg.Background_Image).Kind = Url_Image,
                 "a url() background-image parses as a URL image");
         Assert (Opt_Font.Resolve (Bg.Font_Family).Kind = By_Name,
                 "a font-family list parses as a name");
         Assert (Opt_Bg_Image.Resolve (Grad.Background_Image).Kind
                   = Linear_Gradient_Image,
                 "a linear-gradient() background-image parses as a gradient");
         Assert (Opt_List_Style_Type.Resolve (Lst.List_Style_Type).Kind
                   = List_Style_Custom_String,
                 "a quoted list-style-type parses as a custom string");
         Assert (Opt_List_Style_Image.Resolve (Lst.List_Style_Image).Kind
                   = List_Image_URL,
                 "a url() list-style-image parses as a URL image");
         Assert (Opt_List_Style_Type.Resolve (Hov.List_Style_Type).Kind
                   = List_Style_Square,
                 "the hover rule names a square marker");
         Assert (Opt_List_Style_Image.Resolve (Hov.List_Style_Image).Kind
                   = List_Image_None,
                 "the hover rule clears the marker image");
         Assert (Cmt_Bg.Kind = Url_Image
                   and then Text_Of (Cmt_Bg.URI) = "img/a/*keep*/b.png",
                 "a quoted url keeps the comment markers in its path");
         Assert (Cmt_Type.Kind = List_Style_Custom_String
                   and then Text_Of (Cmt_Type.Marker) = "/* kept */",
                 "a quoted marker keeps the comment markers");
         Assert (Cmt_Img.Kind = List_Image_URL
                   and then Text_Of (Cmt_Img.URI) = "img/c/*keep*/d.svg",
                 "an unquoted url keeps the comment markers in its path");
         Assert (Cmt_Font.Kind = By_Name
                   and then Text_Of (Cmt_Font.Name)
                              = "Flat Comment Family, monospace",
                 "a comment between two names keeps them apart");
      end Expect_Parsed;

   begin
      Section ("generated and parsed pipelines agree");

      Adi.CSS_Parser.Load_File (Sheet, Corpus_Path, OK);
      Assert (OK, "corpus file should be readable from the repository root");
      if not OK then
         return;
      end if;

      Compare ("flat-bg",
               Base_Of (Flat_Values_Styles.Flat_Bg_Class_Widget),
               Parsed_Base ("flat-bg"));
      Compare ("flat-grad",
               Base_Of (Flat_Values_Styles.Flat_Grad_Class_Widget),
               Parsed_Base ("flat-grad"));
      Compare ("flat-list",
               Base_Of (Flat_Values_Styles.Flat_List_Class_Widget),
               Parsed_Base ("flat-list"));
      Compare ("flat-list:hover",
               Hover_Of (Flat_Values_Styles.Flat_List_Class_Widget),
               Parsed_Hover ("flat-list"));
      Compare ("flat-comment",
               Base_Of (Flat_Values_Styles.Flat_Comment_Class_Widget),
               Parsed_Base ("flat-comment"));
      Compare ("flat-calc",
               Base_Of (Flat_Values_Styles.Flat_Calc_Class_Widget),
               Parsed_Base ("flat-calc"));

      Expect_Parsed;
   end Test_Pipeline_Agreement;

   ---------------------------------------------------------------------
   --  Through a source, both modes
   ---------------------------------------------------------------------

   procedure Test_Resolved_Through_Source is
      Generated : Adi.CSS_Source.Style_Source;
      Parsed    : Adi.CSS_Source.Style_Source;
      Gen_W     : constant Box_Handle := Create_Handle;
      Par_W     : constant Box_Handle := Create_Handle;
      OK        : Boolean := False;
   begin
      Section ("a bound widget resolves alike from either pipeline");

      Flat_Values_Styles.Register_Selectors (Generated);
      Adi.CSS_Source.Set_Mode (Generated, Adi.CSS_Source.Static_Mode, OK);
      Assert (OK, "generated stylesheet should install");

      Adi.CSS_Source.Add_Dynamic_File (Parsed, Corpus_Path, OK);
      Assert (OK, "corpus file should load into a dynamic source");
      Adi.CSS_Source.Set_Mode (Parsed, Adi.CSS_Source.Dynamic_Mode, OK);
      Assert (OK, "parsed stylesheet should install");

      Adi.CSS_Source.Bind_Class (Generated, "flat-list", +Gen_W);
      Adi.CSS_Source.Bind_Class (Parsed, "flat-list", +Par_W);

      declare
         G : constant Resolved_Style :=
           Get_Resolved_Part_Style (+Gen_W, Main_Part);
         P : constant Resolved_Style :=
           Get_Resolved_Part_Style (+Par_W, Main_Part);
      begin
         Assert (G.List_Style_Type = P.List_Style_Type,
                 "base: the resolved marker string agrees");
         Assert (G.List_Style_Image = P.List_Style_Image,
                 "base: the resolved marker image agrees");
      end;

      Set_Hovered (+Gen_W);
      Set_Hovered (+Par_W);

      declare
         G : constant Resolved_Style :=
           Get_Resolved_Part_Style (+Gen_W, Main_Part);
         P : constant Resolved_Style :=
           Get_Resolved_Part_Style (+Par_W, Main_Part);
      begin
         Assert (G.List_Style_Type = P.List_Style_Type,
                 "hover: the resolved marker string agrees");
         Assert (G.List_Style_Image = P.List_Style_Image,
                 "hover: the resolved marker image agrees");
         Assert (G.List_Style_Type.Kind = List_Style_Square,
                 "hover: the marker resolves to a square");
      end;
   end Test_Resolved_Through_Source;

begin
   Start_Suite ("Style flat values test");

   Test_Finalization;
   Report_Sizes;
   Test_Text_Bounds;
   Test_Parser_Drops_Over_Long;
   Test_Pipeline_Agreement;
   Test_Resolved_Through_Source;

   Finish;
end Style_Flat_Values_Test;
