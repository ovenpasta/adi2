pragma Ada_2022;

with Ada.Exceptions;
with Adi.Animation;
with Adi.CSS_Parser;
with Adi.CSS_Styles;      use Adi.CSS_Styles;
with Adi.Font;
with Adi.Render;
with Adi.SDL;             use Adi.SDL;
with Adi.SDL.Render;      use Adi.SDL.Render;
with Adi.SDL.Surface;     use Adi.SDL.Surface;
with Adi.SDL.PixelFormat; use Adi.SDL.PixelFormat;
with Adi.SDL.TTF;
with Adi.Widget;          use Adi.Widget;
with Adi.Widget.Box;      use Adi.Widget.Box;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Interfaces.C;        use Interfaces.C;
with Test_Support;        use Test_Support;

--  Colours as they paint, drawn with a software renderer: past their
--  range, clamped (CSS Color 4 §4, §5), in a widget styled from parsed
--  declarations or from Ada values and in a document; the Color 4
--  forms; and currentColor in a document and in a widget.

procedure Color_Range_Test is

   package HV renames Adi.Widget.Html_View;
   package HVT renames Adi.Widget.Html_View.Testing;

   Canvas_W : constant := 120;
   Canvas_H : constant := 120;

   type RGB_Pixel is record
      R, G, B : Natural;
   end record;

   Backdrop : constant RGB_Pixel := (60, 60, 60);

   Canvas   : SDL_Surface_Ptr;
   Renderer : SDL_Renderer_Ptr;

   function Pixel (X, Y : Natural) return RGB_Pixel is
      PR, PG, PB, PA : aliased Uint8;
   begin
      if Boolean (SDL_ReadSurfacePixel
                    (Canvas, int (X), int (Y),
                     PR'Access, PG'Access, PB'Access, PA'Access))
      then
         return (Natural (PR), Natural (PG), Natural (PB));
      end if;
      return (0, 0, 0);
   end Pixel;

   function Near (P, Want : RGB_Pixel) return Boolean is
     (abs (P.R - Want.R) <= 2
      and then abs (P.G - Want.G) <= 2
      and then abs (P.B - Want.B) <= 2);

   function Image (P : RGB_Pixel) return String is
     (P.R'Image & P.G'Image & P.B'Image);

   procedure Clear is
      Unused : Adi.SDL.C_bool;
   begin
      Unused := SDL_SetRenderDrawColor
        (Renderer, Uint8 (Backdrop.R), Uint8 (Backdrop.G),
         Uint8 (Backdrop.B), 255);
      Unused := SDL_RenderClear (Renderer);
      --  As a window draws: blending, so an alpha shows.
      Unused := SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND);
   end Clear;

   --  Draws H at 20, 20 in 80 by 80; False if drawing raised.
   function Paint (H : Widget_Handle; What : String) return Boolean is
      Ctx    : Adi.Render.Render_Context;
      Unused : Adi.SDL.C_bool;
   begin
      Clear;
      Adi.Render.Create (Ctx, Renderer);
      Set_Geometry (H, (X => 20.0, Y => 20.0, Width => 80.0, Height => 80.0));
      Build_Items (H);
      Render_Tree (H, Ctx);
      Unused := SDL_RenderPresent (Renderer);
      Adi.Render.Destroy (Ctx);
      return True;
   exception
      when E : others =>
         Adi.Render.Destroy (Ctx);
         Assert (False, What & ": drawing raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
         return False;
   end Paint;

   --  As Paint, through Update, which applies styles and transitions
   --  to the items as a frame does.
   function Paint_Frame (H : Widget_Handle; What : String) return Boolean is
      Ctx    : Adi.Render.Render_Context;
      Unused : Adi.SDL.C_bool;
   begin
      Clear;
      Adi.Render.Create (Ctx, Renderer);
      Set_Geometry (H, (X => 20.0, Y => 20.0, Width => 80.0, Height => 80.0));
      Update (H);
      Render_Tree (H, Ctx);
      Unused := SDL_RenderPresent (Renderer);
      Adi.Render.Destroy (Ctx);
      return True;
   exception
      when E : others =>
         Adi.Render.Destroy (Ctx);
         Assert (False, What & ": drawing raised "
                 & Ada.Exceptions.Exception_Name (E) & " "
                 & Ada.Exceptions.Exception_Message (E));
         return False;
   end Paint_Frame;

   function Rules (Pairs : String) return Style_Rules is
      R     : Style_Rules := (others => <>);
      First : Positive := Pairs'First;
   begin
      --  "name:value;name:value"
      for K in Pairs'Range loop
         if Pairs (K) = ';' or else K = Pairs'Last then
            declare
               Last : constant Natural := (if Pairs (K) = ';' then K - 1 else K);
               D    : String renames Pairs (First .. Last);
            begin
               for J in D'Range loop
                  if D (J) = ':' then
                     R := Merge (R, Adi.CSS_Parser.Declaration_Rules
                                      (D (D'First .. J - 1), D (J + 1 .. D'Last)));
                     exit;
                  end if;
               end loop;
            end;
            First := K + 1;
         end if;
      end loop;
      return R;
   end Rules;

   procedure Paint_Box (S : Style_Rules; What : String; Want : RGB_Pixel) is
      Box : constant Box_Handle := Create_Handle;
   begin
      Set_Part_Styles
        (+Box, [Main_Part => (Style => From (S).Build, Enabled => True),
                others    => <>]);
      if Paint (+Box, What) then
         Assert (Near (Pixel (60, 60), Want),
                 What & ": the middle is" & Image (Pixel (60, 60)));
      end if;
   end Paint_Box;

   procedure Test_Parsed is
   begin
      Section ("Parsed declarations paint clamped");
      Paint_Box (Rules ("background-color:rgb(300,0,0)"),
                 "rgb(300,0,0)", (255, 0, 0));
      Paint_Box (Rules ("background-color:rgba(0,0,255,2)"),
                 "rgba(0,0,255,2)", (0, 0, 255));
      Paint_Box (Rules ("background-color:rgba(0,0,255,-1)"),
                 "rgba(0,0,255,-1)", Backdrop);
      Paint_Box (Rules ("background-color:#00ff00;border:8px solid rgba(9999,0,0,7);"
                        & "outline:4px solid rgb(0,999,0);"
                        & "box-shadow:2px 2px 4px rgba(0,0,0,9)"),
                 "border, outline and shadow past range", (0, 255, 0));
      Paint_Box (Rules ("background-image:linear-gradient(rgba(400,0,0,3),rgba(400,0,0,3))"),
                 "gradient stops past range", (255, 0, 0));
   end Test_Parsed;

   procedure Test_Values is
   begin
      Section ("Ada values past range paint clamped");
      Paint_Box ((Background_Color => Set_Bg (RGB (300, 0, 0)), others => <>),
                 "RGB (300, 0, 0)", (255, 0, 0));
      Paint_Box ((Background_Color => Set_Bg (RGBA (0, 0, 255, 2.0)), others => <>),
                 "RGBA (0, 0, 255, 2.0)", (0, 0, 255));
      Paint_Box ((Background_Color => Set_Bg (RGBA (0, 0, 255, -0.5)), others => <>),
                 "RGBA (0, 0, 255, -0.5)", Backdrop);
   end Test_Values;

   procedure Test_Document is
      W : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("A document paints clamped");
      HV.Set_HTML
        (W,
         "<body style='margin:0'>"
         & "<div style='height:30px;background:rgb(300,0,0);"
         & "border-bottom:4px solid rgba(0,0,0,5);outline:2px solid rgba(1,2,3,-4)'></div>"
         & "<p style='margin:0;color:rgba(0,0,0,2);text-decoration:underline;"
         & "text-decoration-color:rgba(999,0,0,3)'>text</p>"
         & "<div style='height:30px;background:linear-gradient(rgba(0,0,999,9),blue)'></div>"
         & "</body>");
      if Paint (HV."+" (W), "document") then
         Assert (Near (Pixel (60, 30), (255, 0, 0)),
                 "document: rgb(300,0,0) paints red:" & Image (Pixel (60, 30)));
      end if;
   end Test_Document;

   --  Whether any pixel of the canvas is near Want.
   function Painted (Want : RGB_Pixel) return Boolean is
   begin
      for Y in 0 .. Canvas_H - 1 loop
         for X in 0 .. Canvas_W - 1 loop
            if Near (Pixel (X, Y), Want) then
               return True;
            end if;
         end loop;
      end loop;
      return False;
   end Painted;

   procedure Paint_Only (W : HV.Html_View_Handle) is
   begin
      if not Paint (HV."+" (W), "document") then
         null;
      end if;
   end Paint_Only;

   procedure Paint_Document (HTML, What : String) is
      W : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      HV.Set_HTML (W, "<body style='margin:0'>" & HTML & "</body>");
      if not Paint (HV."+" (W), What) then
         null;
      end if;
   end Paint_Document;

   procedure Test_Document_Syntax is
   begin
      Section ("A document paints the CSS Color 4 forms");
      Paint_Document ("<div style='height:40px;background:oklch(62.8% 0.2577 29.23)'></div>",
                      "oklch()");
      Assert (Near (Pixel (60, 30), (255, 0, 0)), "oklch() paints red:" & Image (Pixel (60, 30)));
      Paint_Document ("<div style='height:40px;background:color-mix(in srgb, red 40%, blue)'></div>",
                      "color-mix()");
      Assert (Near (Pixel (60, 30), (102, 0, 153)), "color-mix() paints:" & Image (Pixel (60, 30)));
      Paint_Document ("<div style='height:40px;background:hsl(120 100% 25%)'></div>", "hsl()");
      Assert (Near (Pixel (60, 30), (0, 128, 0)), "hsl() paints:" & Image (Pixel (60, 30)));
   end Test_Document_Syntax;

   --  currentcolor is the element's own color (CSS Color 4 §6.4).
   --  text-decoration as it paints, over spaces: no glyph is drawn.
   procedure Test_Decorations is
      Spaces : constant String := "&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;";

      procedure Paint_Spaces (Outer, Inner : String) is
      begin
         Paint_Document
           ("<p style='margin:0;font-size:28px'><span style='" & Outer & "'><span style='" & Inner
            & "'>" & Spaces & "</span></span></p>", Outer & " / " & Inner);
      end Paint_Spaces;

      function Is_Line (X, Y : Natural) return Boolean is (Near (Pixel (X, Y), (0, 0, 255)));
      --  Rows of blue at column X.
      function Rows (X : Natural) return Natural is
      begin
         return N : Natural := 0 do
            for Y in 0 .. Canvas_H - 1 loop
               N := N + Boolean'Pos (Is_Line (X, Y));
            end loop;
         end return;
      end Rows;

      --  Changes to and from blue along the first row that holds any.
      function Changes return Natural is
      begin
         return N : Natural := 0 do
            for Y in 0 .. Canvas_H - 1 loop
               for X in 1 .. Canvas_W - 1 loop
                  N := N + Boolean'Pos (Is_Line (X, Y) /= Is_Line (X - 1, Y));
               end loop;
               exit when N > 0;
            end loop;
         end return;
      end Changes;

      Blue : constant String := "color:rgb(0,0,255);text-decoration:underline";
   begin
      Section ("text-decoration paints as the box that set it says");
      Paint_Spaces (Blue, "color:rgb(255,0,0)");
      Assert (Rows (40) = 2 and then not Painted ((255, 0, 0)),
              "the line is of the outer box's color:" & Rows (40)'Image);
      Assert (Changes = 2, "and unbroken");
      Paint_Spaces (Blue, "font-size:56px");
      Assert (Rows (40) = 2, "and of its font's thickness:" & Rows (40)'Image);
      Paint_Spaces (Blue, "text-decoration:line-through rgb(255,0,0)");
      Assert (Rows (40) = 2 and then Painted ((255, 0, 0)), "two boxes' lines both paint");
      Paint_Spaces (Blue & " 5px", "");
      Assert (Rows (40) = 5, "a thickness:" & Rows (40)'Image);
      Paint_Spaces (Blue & " double", "");
      Assert (Rows (40) = 4, "double is two lines:" & Rows (40)'Image);
      Paint_Spaces (Blue & " overline line-through", "");
      Assert (Rows (40) = 6, "three lines of one box:" & Rows (40)'Image);
      for Style in Decoration_Dotted .. Decoration_Wavy loop
         declare
            Name : constant String :=
              (case Style is
                  when Decoration_Dotted => "dotted",
                  when Decoration_Dashed => "dashed",
                  when others            => "wavy");
         begin
            Paint_Spaces (Blue & " " & Name, "");
            Assert (Changes > 4, Name & " is broken along its row:" & Changes'Image);
         end;
      end loop;
   end Test_Decorations;

   procedure Test_Current_Color is
   begin
      Section ("currentColor paints the element's color");
      Paint_Document ("<div style='height:40px;color:rgb(0,0,255);border:8px solid'></div>",
                      "border without a colour");
      Assert (Near (Pixel (60, 23), (0, 0, 255)),
              "a border without a colour is the color:" & Image (Pixel (60, 23)));

      Paint_Document ("<div style='height:40px;color:lime;border:8px solid currentColor'></div>",
                      "border: currentColor");
      Assert (Near (Pixel (60, 23), (0, 255, 0)),
              "border: currentColor is the color:" & Image (Pixel (60, 23)));

      Paint_Document ("<div style='color:red;border:4px solid'>"
                      & "<div style='height:40px;margin:8px;color:blue;border:8px solid'></div></div>",
                      "nested borders");
      Assert (Near (Pixel (60, 21), (255, 0, 0)), "the outer border is the outer color:"
              & Image (Pixel (60, 21)));
      Assert (Near (Pixel (60, 36), (0, 0, 255)), "the inner border is the inner color:"
              & Image (Pixel (60, 36)));

      --  Inherited as the keyword, used against each element's color.
      Paint_Document ("<div style='color:red;border:4px solid'>"
                      & "<div style='height:40px;margin:8px;color:blue;border:8px solid;"
                      & "border-color:inherit'></div></div>",
                      "border-color: inherit of currentColor");
      Assert (Near (Pixel (60, 21), (255, 0, 0)), "the parent's border is its color:"
              & Image (Pixel (60, 21)));
      Assert (Near (Pixel (60, 36), (0, 0, 255)),
              "border-color: inherit takes the keyword, so the child's color:"
              & Image (Pixel (60, 36)));
      Paint_Document ("<div style='color:lime;background:currentColor'>"
                      & "<div style='height:40px;color:blue;background:inherit'></div></div>",
                      "background: inherit of currentColor");
      Assert (Near (Pixel (60, 30), (0, 0, 255)),
              "background: inherit takes the keyword:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='height:40px;color:rgb(0,128,0);background:currentColor'></div>",
                      "background: currentColor");
      Assert (Near (Pixel (60, 30), (0, 128, 0)),
              "background: currentColor is the color:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='color:rgb(200,0,200)'><div style='height:40px;color:currentColor;"
                      & "background:currentColor'></div></div>",
                      "color: currentColor");
      Assert (Near (Pixel (60, 30), (200, 0, 200)),
              "color: currentColor inherits:" & Image (Pixel (60, 30)));

      Paint_Document ("<div style='height:40px;width:40px;margin:20px;color:rgb(255,128,0);"
                      & "box-shadow:0 0 0 6px currentColor'></div>",
                      "box-shadow: currentColor");
      Assert (Painted ((255, 128, 0)), "a box-shadow in currentColor is the color");

      Paint_Document ("<p style='margin:0;font-size:30px;color:rgb(0,160,255);"
                      & "text-decoration:underline'>____</p>",
                      "underline");
      Assert (Painted ((0, 160, 255)), "text and underline paint in the color");

      Paint_Document ("<svg width='40' height='40' style='color:rgb(255,0,128)'>"
                      & "<rect width='40' height='40' fill='currentColor'/></svg>",
                      "svg fill");
      Assert (Painted ((255, 0, 128)), "an svg fill of currentColor is the color");

      --  At the root, color: currentColor inherits the view's text color.
      declare
         W : constant HV.Html_View_Handle := HV.Create_Handle;
      begin
         Set_Part_Styles
           (HV."+" (W),
            [Text_Part => (Style => From ((Color => Set (RGB (0, 0, 255)), others => <>)).Build,
                           Enabled => True),
             others    => <>]);
         HV.Set_HTML (W, "<html style='color:currentColor'><body style='margin:0'>"
                      & "<div style='height:40px;border:8px solid'></div></body></html>");
         if Paint (HV."+" (W), "root color: currentColor") then
            Assert (Near (Pixel (60, 23), (0, 0, 255)),
                    "root color: currentColor is the view's text color:" & Image (Pixel (60, 23)));
         end if;
      end;

      --  With no parent, color: currentColor is the initial color, so no
      --  style keeps the keyword.
      declare
         W     : constant HV.Html_View_Handle := HV.Create_Handle;
         Found : Boolean;
      begin
         HV.Set_HTML (W, "<body style='color:currentColor;border:2px solid'></body>");
         Paint_Only (W);
         declare
            S : constant Resolved_Style := HVT.Element_Style (W, "", Found);
         begin
            Assert (Found and then S.Color = Default_Color,
                    "a root color: currentColor with no parent is the initial color");
            Assert (S.Border_Color = Border_Color (C (Current_Color)),
                    "and its border colour stays the keyword");
         end;
      end;
   end Test_Current_Color;

   --  A box styled S, Hover over it on hover, Pressed over both when
   --  pressed, Text over its text part.
   function Styled_Box
     (S       : Style_Rules;
      Hover   : Style_Rules := (others => <>);
      Text    : Style_Rules := (others => <>);
      Pressed : Style_Rules := (others => <>)) return Box_Handle
   is
      Box : constant Box_Handle := Create_Handle;
   begin
      Set_Part_Styles
        (+Box,
         [Main_Part => (Style => From (S).On (When_State (State_Hovered), Hover)
                                         .On (When_State (State_Pressed), Pressed).Build,
                        Enabled => True),
          Text_Part => (Style => From (Text).Build, Enabled => True),
          others    => <>]);
      return Box;
   end Styled_Box;

   function Main_Of (B : Box_Handle) return Resolved_Style is
     (Get_Resolved_Part_Style (+B, Main_Part));

   function Edge_Color (S : Resolved_Style; E : Edge) return Color_Value is
     (case S.Border_Color.Kind is
         when Gap_Uniform => S.Border_Color.All_Edges,
         when Per_Edge    => S.Border_Color.Edges (E));

   function Same (A, B : Color_Value) return Boolean is
      AR, AG, AB, BR, BG, BB : Natural;
      AA, BA : Float;
   begin
      Normalize_Color (A, AR, AG, AB, AA);
      Normalize_Color (B, BR, BG, BB, BA);
      return abs (AR - BR) <= 2 and then abs (AG - BG) <= 2
        and then abs (AB - BB) <= 2 and then abs (AA - BA) < 0.01;
   end Same;

   --  currentColor in a widget is the part's own color (CSS Color 4 §6.4).
   procedure Test_Widget_Current_Color is
   begin
      Section ("currentColor in a widget is the part's color");

      if Paint (+Styled_Box (Rules ("color:rgb(0,0,255);border:8px solid")),
                "widget border without a colour")
      then
         Assert (Near (Pixel (60, 23), (0, 0, 255)),
                 "a widget border without a colour is the color:" & Image (Pixel (60, 23)));
      end if;

      if Paint (+Styled_Box (Rules ("color:lime;border:8px solid currentColor")),
                "widget border: currentColor")
      then
         Assert (Near (Pixel (60, 23), (0, 255, 0)),
                 "border: currentColor is the color:" & Image (Pixel (60, 23)));
      end if;

      if Paint (+Styled_Box (Rules ("color:rgb(0,128,0);background-color:currentColor")),
                "widget background: currentColor")
      then
         Assert (Near (Pixel (60, 60), (0, 128, 0)),
                 "background: currentColor is the color:" & Image (Pixel (60, 60)));
      end if;

      if Paint (+Styled_Box (Rules ("color:rgb(255,0,128);outline:4px solid")),
                "widget outline without a colour")
      then
         Assert (Near (Pixel (60, 18), (255, 0, 128)),
                 "an outline without a colour is the color:" & Image (Pixel (60, 18)));
      end if;

      if Paint (+Styled_Box (Rules ("color:rgb(255,128,0);box-shadow:0 0 0 6px currentColor")),
                "widget box-shadow: currentColor")
      then
         Assert (Painted ((255, 128, 0)), "a box-shadow in currentColor is the color");
      end if;

      if Paint (+Styled_Box (Rules ("color:rgb(0,160,255);"
                                    & "background-image:linear-gradient(currentColor,currentColor)")),
                "widget gradient of currentColor")
      then
         Assert (Near (Pixel (60, 60), (0, 160, 255)),
                 "gradient stops of currentColor are the color:" & Image (Pixel (60, 60)));
      end if;

      declare
         S : constant Resolved_Style :=
           Main_Of (Styled_Box (Rules ("border:2px solid;outline:1px solid")));
      begin
         Assert (Same (Edge_Color (S, Top), C (Black)) and then Same (S.Outline_Color, C (Black)),
                 "with no color, a border and outline without a colour are black");
         Assert (S.Current_Colored
                   = Current_Color_Fields'[CC_Background | CC_Shadow => False,
                                           others => True],
                 "the resolved style names the fields taken from currentColor");
      end;

      declare
         S : constant Resolved_Style :=
           Main_Of (Styled_Box (Rules ("color:blue;border:2px solid;border-top-color:red")));
      begin
         Assert (Same (Edge_Color (S, Top), C (Red))
                 and then Same (Edge_Color (S, Left), C (Blue)),
                 "an edge with a colour keeps it, the others take the color");
         Assert (not S.Current_Colored (CC_Border_Top)
                 and then S.Current_Colored (CC_Border_Left),
                 "only the edges in currentColor are named");
      end;

      --  color: currentColor is inherit; a widget's main part inherits
      --  from nothing, so it is the initial color.
      declare
         S : constant Resolved_Style :=
           Main_Of (Styled_Box (Rules ("color:currentColor;border:2px solid")));
      begin
         Assert (S.Color = Default_Color, "a main part's color: currentColor is the initial color");
         Assert (Same (Edge_Color (S, Top), C (Black)), "and its border is black");
      end;

      Section ("currentColor in a widget follows state and part inheritance");
      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:blue;border:2px solid;box-shadow:0 0 0 2px currentColor"),
                       Hover => Rules ("color:red"));
      begin
         Assert (Same (Edge_Color (Main_Of (B), Top), C (Blue)), "the border is the color");
         Set_Hovered (+B);
         Assert (Same (Edge_Color (Main_Of (B), Top), C (Red))
                 and then Same (Main_Of (B).Box_Shadow.Color, C (Red)),
                 "a state changing color moves the border and shadow with it");
         Set_Hovered (+B, False);
         Assert (Same (Edge_Color (Main_Of (B), Top), C (Blue)), "and back");
      end;

      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:green"),
                       Hover => Rules ("color:red"),
                       Text  => Rules ("border:2px solid"));
      begin
         Assert (Same (Edge_Color (Get_Resolved_Part_Style (+B, Text_Part), Top), C (Green)),
                 "a sub-part's border is the color it inherits");
         Set_Hovered (+B);
         Assert (Same (Edge_Color (Get_Resolved_Part_Style (+B, Text_Part), Top), C (Red)),
                 "and follows the main part's state");
      end;

      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:green"),
                       Text => Rules ("color:currentColor;outline:1px solid"));
         T : constant Resolved_Style := Get_Resolved_Part_Style (+B, Text_Part);
      begin
         Assert (Same (T.Color, C (Green)) and then Same (T.Outline_Color, C (Green)),
                 "a sub-part's color: currentColor inherits the main part's");
      end;

      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:green"),
                       Text => Rules ("color:red;border:2px solid"));
      begin
         Assert (Same (Edge_Color (Get_Resolved_Part_Style (+B, Text_Part), Top), C (Red)),
                 "a sub-part's own color is its border's");
      end;
   end Test_Widget_Current_Color;

   procedure Test_Widget_Current_Color_Transition is
      function Used (Pairs : String) return Resolved_Style is
         S : Resolved_Style := Resolve (Rules (Pairs));
      begin
         Use_Current_Color (S);
         return S;
      end Used;
   begin
      Section ("currentColor in a widget moves with a transition on color");
      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:rgb(255,0,0);border:8px solid;transition:color 1s linear"),
                       Hover => Rules ("color:rgb(0,0,255)"));
      begin
         if Paint_Frame (+B, "transition start") then
            Set_Hovered (+B);
            if Paint_Frame (+B, "transition begun") then
               Tick_Animations (+B, 0.5);
               if Paint_Frame (+B, "transition halfway") then
                  declare
                     P : constant RGB_Pixel := Pixel (60, 23);
                  begin
                     Assert (P.R in 120 .. 135 and then P.G <= 2 and then P.B in 120 .. 135,
                             "halfway, the border is halfway between the colors:" & Image (P));
                  end;
               end if;
            end if;
         end if;
      end;

      declare
         From : constant Resolved_Style :=
           Used ("color:red;border:2px solid green;transition:color 1s");
         To   : constant Resolved_Style :=
           Used ("color:blue;border:2px solid;transition:color 1s");
         Mid  : constant Resolved_Style := Adi.Animation.Interpolate (From, To, 0.5);
      begin
         Assert (Same (Edge_Color (Mid, Top), Mid.Color),
                 "a border taking currentColor, not transitioning itself, is the moving color");
      end;

      --  Toward the color as it moves, not toward the target's.
      declare
         From : constant Resolved_Style :=
           Used ("color:red;border:2px solid green;transition:color 1s, border-color 1s");
         To   : constant Resolved_Style :=
           Used ("color:blue;border:2px solid;transition:color 1s, border-color 1s");
         Mid  : constant Resolved_Style := Adi.Animation.Interpolate (From, To, 0.5);
      begin
         Assert (Same (Mid.Color, RGBA (128, 0, 128, 1.0))
                 and then Same (Edge_Color (Mid, Top), RGBA (64, 64, 64, 1.0)),
                 "a border transitioning itself moves from its colour to the moving color");
         Assert (not Mid.Current_Colored (CC_Border_Top),
                 "and, part way, is a colour of its own");
         declare
            Again : constant Resolved_Style :=
              Adi.Animation.Interpolate
                (Mid, Used ("color:lime;border:2px solid;transition:color 1s, border-color 1s"),
                 0.0);
         begin
            Assert (Same (Edge_Color (Again, Top), Edge_Color (Mid, Top)),
                    "a transition from there starts where the border stands");
         end;
      end;

      --  Taken from currentcolor at both ends, the border is the color's
      --  value: with color not transitioning it snaps with it.
      declare
         From : constant Resolved_Style :=
           Used ("color:red;border:2px solid;transition:border-color 1s");
         To   : constant Resolved_Style :=
           Used ("color:blue;border:2px solid;transition:border-color 1s");
         Mid  : constant Resolved_Style := Adi.Animation.Interpolate (From, To, 0.5);
      begin
         Assert (Same (Edge_Color (Mid, Top), C (Blue))
                 and then Mid.Current_Colored (CC_Border_Top),
                 "a border of currentcolor at both ends snaps with the color");
      end;

      --  Interrupted part way and sent to a third target, the border
      --  carries on from where it stands.
      declare
         B : constant Box_Handle :=
           Styled_Box (Rules ("color:rgb(255,0,0);border:8px solid rgb(0,128,0);"
                              & "transition:color 1s linear, border-color 1s linear"),
                       Hover   => Rules ("color:rgb(0,0,255);border-color:currentColor"),
                       Pressed => Rules ("color:rgb(0,255,0)"));
         function Near_4 (P, Want : RGB_Pixel) return Boolean is
           (abs (P.R - Want.R) <= 4 and then abs (P.G - Want.G) <= 4
            and then abs (P.B - Want.B) <= 4);
      begin
         if Paint_Frame (+B, "interrupted start") then
            Set_Hovered (+B);
            if Paint_Frame (+B, "interrupted begun") then
               Tick_Animations (+B, 0.5);
               if Paint_Frame (+B, "interrupted halfway") then
                  Assert (Near_4 (Pixel (60, 23), (64, 64, 64)),
                          "halfway, the border is halfway to the moving color:"
                          & Image (Pixel (60, 23)));
                  Set_Pressed (+B);
                  if Paint_Frame (+B, "retargeted") then
                     Assert (Near_4 (Pixel (60, 23), (64, 64, 64)),
                             "retargeted, the border starts where it stood:"
                             & Image (Pixel (60, 23)));
                     Tick_Animations (+B, 1.5);
                     if Paint_Frame (+B, "retargeted done") then
                        Assert (Near (Pixel (60, 23), (0, 255, 0)),
                                "and ends at the new color:" & Image (Pixel (60, 23)));
                     end if;
                  end if;
               end if;
            end if;
         end if;
      end;
   end Test_Widget_Current_Color_Transition;

begin
   Start_Suite ("Color Range Test");

   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Adi.Font.Set_Default_Font
     (Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"));

   Canvas := SDL_CreateSurface (int (Canvas_W), int (Canvas_H),
                                SDL_PIXELFORMAT_RGBA32);
   Assert (Canvas /= null, "SDL should provide a surface");
   if Canvas /= null then
      Renderer := SDL_CreateSoftwareRenderer (Canvas);
      Assert (Renderer /= null, "SDL should provide a software renderer");
      if Renderer /= null then
         Test_Parsed;
         Test_Values;
         Test_Document;
         Test_Document_Syntax;
         Test_Decorations;
         Test_Current_Color;
         Test_Widget_Current_Color;
         Test_Widget_Current_Color_Transition;
         SDL_DestroyRenderer (Renderer);
      end if;
      SDL_DestroySurface (Canvas);
   end if;

   Finish;
end Color_Range_Test;
