pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;
with Adi.CSS_Styles;  use Adi.CSS_Styles;
with Adi.Resolved_Styles; use Adi.Resolved_Styles;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  Presentational attributes as HTML's rendering section maps them.
procedure Html_View_Attributes_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Core.Pixel_Type;
   use type Adi.Widget.Item_Kind;

   W : constant HV.Html_View_Handle := HV.Create_Handle;

   --  As a browser's sheet has them, below the hints.
   Default_Sheet : constant String :=
     "body { font-size: 16px; line-height: 1.5 }"
     & " td, th { padding: 1px } th { font-weight: 700; text-align: center }"
     & " a { color: #0000ee }";

   procedure Lay_Out (HTML : String; Default : String := Default_Sheet) is
   begin
      HV.Set_Default_Stylesheet_String (W, Default);
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   function Rules (Id : String) return Style_Rules is
      Found : Boolean;
      R     : constant Style_Rules := T.Element_Rules (W, Id, Found);
   begin
      Assert (Found, "element #" & Id & " has a cascade");
      return R;
   end Rules;

   function Text_Item (Needle : String) return Natural is
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item and then To_String (It.Text_Content) = Needle then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Text_Item;

   function Box_Of (Needle : String) return Adi.Core.Rectangle is
     (if Text_Item (Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
      else Adi.Widget.Get_Item (+W, Text_Item (Needle)).Geometry);

   function Is_RGB (C : Color_Value; R, G, B : Natural) return Boolean is
     (C.Kind = RGB and then C.R = R and then C.G = G and then C.B = B);

   --  Panels whose background is drawn by Match, and whether one of them
   --  covers the view.
   function Panels_Where
     (Match    : not null access function (S : Resolved_Style) return Boolean;
      Covering : out Boolean) return Natural
   is
      N : Natural := 0;
   begin
      Covering := False;
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
              and then Match (Ref (It.Style_Override).all)
            then
               N := N + 1;
               Covering := Covering
                 or else (It.Geometry.Width >= 640.0 and then It.Geometry.Height >= 600.0);
            end if;
         end;
      end loop;
      return N;
   end Panels_Where;

   --  Panels drawn in R, G, B, and whether one of them covers the view.
   function Panels_In (R, G, B : Natural; Covering : out Boolean) return Natural is
      N : Natural := 0;
   begin
      Covering := False;
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
              and then Is_RGB (Ref (It.Style_Override).Background_Color, R, G, B)
            then
               N := N + 1;
               Covering := Covering
                 or else (It.Geometry.Width >= 640.0 and then It.Geometry.Height >= 600.0);
            end if;
         end;
      end loop;
      return N;
   end Panels_In;

   function Background_Is (Id : String; R, G, B : Natural) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return Opt_Bg_Color.Is_Set (S.Background_Color)
        and then Is_RGB (S.Background_Color.Value, R, G, B);
   end Background_Is;

   function No_Background (Id : String) return Boolean is
     (not Opt_Bg_Color.Is_Set (Rules (Id).Background_Color));

   function Color_Is (Id : String; R, G, B : Natural) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return Opt_Text_Color.Is_Set (S.Color) and then Is_RGB (S.Color.Value, R, G, B);
   end Color_Is;

   function Align_Is (Id : String; A : Text_Align_Value) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return Opt_Text_Align.Is_Set (S.Text_Align) and then S.Text_Align.Value = A;
   end Align_Is;

   function Width_Is (Id : String; L : Length_Value) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return Opt_Size.Is_Set (S.Width) and then S.Width.Value = Size (L);
   end Width_Is;

   function Padding_Is (Id : String; L : Length_Value) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return (for all E in Edge => Opt_Length.Is_Set (S.Padding (E))
                                   and then S.Padding (E).Value = L);
   end Padding_Is;

   function Border_Is (Id : String; Width : Natural; Style : Border_Style_Kind) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return (for all E in Edge =>
                Opt_Length.Is_Set (S.Border_Width (E))
                and then S.Border_Width (E).Value = Px (Width)
                and then Opt_Edge_Style.Is_Set (S.Border_Style (E))
                and then S.Border_Style (E).Value = Style);
   end Border_Is;

   function No_Border (Id : String) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return (for all E in Edge => not Opt_Length.Is_Set (S.Border_Width (E)));
   end No_Border;

   function VAlign_Is (Id : String; V : Vertical_Align_Value) return Boolean is
      S : constant Style_Rules := Rules (Id);
   begin
      return Opt_Vertical_Align.Is_Set (S.Vertical_Align) and then S.Vertical_Align.Value = V;
   end VAlign_Is;

   procedure Test_Legacy_Colors is
      procedure Check (Value : String; R, G, B : Natural) is
      begin
         Lay_Out ("<table><tr><td id=""c"" bgcolor=""" & Value & """>x</td></tr></table>");
         Assert (Background_Is ("c", R, G, B), "bgcolor=""" & Value & """");
      end Check;

      procedure Refused (Value : String) is
      begin
         Lay_Out ("<table><tr><td id=""c"" bgcolor=""" & Value & """>x</td></tr></table>");
         Assert (No_Background ("c"), "bgcolor=""" & Value & """ is no colour");
      end Refused;
   begin
      Section ("legacy colours");
      Check ("#ff6600", 255, 102, 0);
      Check ("#F6F6EF", 246, 246, 239);
      Check ("#f60", 255, 102, 0);
      Check ("ff6600", 255, 102, 0);
      Check ("  #abcdef  ", 171, 205, 239);
      Check ("#zzzzzz", 0, 0, 0);
      Check ("chucknorris", 192, 0, 0);
      Check ("sick", 0, 192, 0);
      Check ("crap", 192, 160, 0);
      Check ("#123456789abc", 16#12#, 16#56#, 16#9a#);
      Check ("#1", 16#01#, 0, 0);
      Check ("#", 0, 0, 0);
      Check ("#0000001100002200003300", 0, 0, 16#33#);
      Check ("#fg0", 16#0f#, 0, 0);
      Lay_Out ("<table><tr><td id=""c"" bgcolor=""Red"">x</td></tr></table>");
      Assert (Opt_Bg_Color.Is_Set (Rules ("c").Background_Color)
              and then Rules ("c").Background_Color.Value = C (Red),
              "bgcolor=Red is the named colour");
      Refused ("");
      Refused ("transparent");
      Refused ("TRANSPARENT");
      Lay_Out ("<table><tr><td id=""c"" bgcolor=""inherit"">x</td></tr></table>");
      Assert (Background_Is ("c", 0, 16#e0#, 0), "bgcolor=inherit is read as hex");
      Lay_Out ("<table><tr><td id=""c"" bgcolor>x</td></tr></table>");
      Assert (No_Background ("c"), "bgcolor without a value is no colour");
      declare
         Long : Unbounded_String := To_Unbounded_String ("#");
      begin
         for K in 1 .. 1000 loop
            Append (Long, "ab");
         end loop;
         Check (To_String (Long), 16#ba#, 16#ab#, 16#ba#);
      end;
   end Test_Legacy_Colors;

   procedure Test_Backgrounds is
   begin
      Section ("bgcolor and text");
      Lay_Out ("<html id=""root""><body id=""b"" bgcolor=""#102030"" text=""#405060"">"
               & "<table id=""t"" bgcolor=""#111111""><thead id=""h"" bgcolor=""#222222"">"
               & "<tr id=""r"" bgcolor=""#333333""><td id=""d"" bgcolor=""#444444"">x</td>"
               & "<th id=""e"" bgcolor=""#555555"">y</th></tr></thead></table>"
               & "<p id=""p"" bgcolor=""#666666"">no</p></body>");
      Assert (Background_Is ("b", 16#10#, 16#20#, 16#30#), "body bgcolor");
      Assert (Color_Is ("b", 16#40#, 16#50#, 16#60#), "body text");
      Assert (No_Background ("root"), "the hints are the body element's alone");
      declare
         Covering : Boolean;
         N        : constant Natural := Panels_In (16#10#, 16#20#, 16#30#, Covering);
      begin
         Assert (Covering and then N = 1, "body bgcolor paints the canvas, and the body's box none");
      end;
      Assert (Background_Is ("t", 16#11#, 16#11#, 16#11#), "table bgcolor");
      Assert (Background_Is ("h", 16#22#, 16#22#, 16#22#), "thead bgcolor");
      Assert (Background_Is ("r", 16#33#, 16#33#, 16#33#), "tr bgcolor");
      Assert (Background_Is ("d", 16#44#, 16#44#, 16#44#), "td bgcolor");
      Assert (Background_Is ("e", 16#55#, 16#55#, 16#55#), "th bgcolor");
      Assert (No_Background ("p"), "p takes no bgcolor");

      Lay_Out ("<style>body { background-color: #000001 }</style>"
               & "<body bgcolor=""#102030""><p>x</p></body>");
      declare
         Covering, Other_Covering : Boolean;
         Sheet_Panels : constant Natural := Panels_In (0, 0, 1, Covering);
         Hint_Panels  : constant Natural := Panels_In (16#10#, 16#20#, 16#30#, Other_Covering);
      begin
         Assert (Sheet_Panels >= 1 and then Covering and then Hint_Panels = 0 and then not Other_Covering,
                 "a sheet's body background wins, on the canvas");
      end;
      Lay_Out ("<style>body.dark { background-color: #000002 }</style>"
               & "<body class=""dark""><p>x</p></body>");
      declare
         Covering : Boolean;
         N        : constant Natural := Panels_In (0, 0, 2, Covering);
      begin
         Assert (Covering and then N = 1, "a rule only the body element matches paints the canvas");
      end;

      Lay_Out ("<style>td { background-color: #0000ff } * { color: #000001 }</style>"
               & "<body id=""b"" text=""red""><table><tr>"
               & "<td id=""d"" bgcolor=""#444444"">x</td></tr></table></body>");
      Assert (Background_Is ("d", 0, 0, 255), "a sheet's background-color wins");
      Assert (Color_Is ("b", 0, 0, 1), "a universal rule wins over text");
      Lay_Out ("<table><tr><td id=""d"" bgcolor=""#444444"" style=""background-color: #00ff00"">"
               & "x</td></tr></table>");
      Assert (Background_Is ("d", 0, 255, 0), "a style attribute wins");
   end Test_Backgrounds;

   --  The canvas takes html's background, else the body's, which then
   --  paints none of its own: once, translucent or not.
   procedure Test_Canvas is
      function Half_Red (S : Resolved_Style) return Boolean is
        (S.Background_Color.Kind = RGBA and then S.Background_Color.RA = 255
         and then S.Background_Color.GA = 0 and then S.Background_Color.BA = 0);
      function Half_Blue (S : Resolved_Style) return Boolean is
        (S.Background_Color.Kind = RGBA and then S.Background_Color.BA = 255
         and then S.Background_Color.RA = 0);
      function Green (S : Resolved_Style) return Boolean is
        (Is_RGB (S.Background_Color, 0, 255, 0));
      function Gradient (S : Resolved_Style) return Boolean is
        (S.Background_Image.Kind = Linear_Gradient_Image);
      Covering : Boolean;
      N        : Natural;
   begin
      Section ("canvas background");
      Lay_Out ("<style>body { background-color: rgba(255, 0, 0, 0.5) }</style>"
               & "<body><p>x</p></body>");
      N := Panels_Where (Half_Red'Access, Covering);
      Assert (N = 1 and then Covering, "a translucent body background paints once, on the canvas");
      Lay_Out ("<style>body { background-image: linear-gradient(#ff0000, #0000ff) }</style>"
               & "<body><p>x</p></body>");
      N := Panels_Where (Gradient'Access, Covering);
      Assert (N = 1 and then Covering, "a body gradient paints once, on the canvas");
      Lay_Out ("<style>body { background-color: rgba(255, 0, 0, 0.5) }</style><p>x</p>");
      N := Panels_Where (Half_Red'Access, Covering);
      Assert (N = 1 and then Covering, "without a body element, once too");
      Lay_Out ("<style>html { background-color: rgba(0, 0, 255, 0.5) }"
               & " body { background-color: #00ff00 }</style><body><p>x</p></body>");
      N := Panels_Where (Half_Blue'Access, Covering);
      Assert (N = 1 and then Covering, "html's background is the canvas's");
      N := Panels_Where (Green'Access, Covering);
      Assert (N = 1 and then not Covering, "and the body's box paints its own");
   end Test_Canvas;

   procedure Test_Links is
   begin
      Section ("link");
      Lay_Out ("<body link=""#ff0000""><a id=""a"" href=""x"">link</a>"
               & "<a id=""n"">anchor</a><a id=""e"" href="""">empty</a></body>");
      Assert (Color_Is ("a", 255, 0, 0), "body link colours a link, over the default sheet");
      Assert (Color_Is ("n", 0, 0, 16#ee#) or else not Opt_Text_Color.Is_Set (Rules ("n").Color)
              or else not Color_Is ("n", 255, 0, 0),
              "an a without href is no link");
      Assert (Color_Is ("e", 255, 0, 0), "an empty href is a link");
      Lay_Out ("<style>a { color: #00ff00 }</style>"
               & "<body link=""#ff0000""><a id=""a"" href=""x"">link</a></body>");
      Assert (Color_Is ("a", 0, 255, 0), "a sheet's a rule wins over link");
      Lay_Out ("<body link=""transparent""><a id=""a"" href=""x"">link</a></body>");
      Assert (Color_Is ("a", 0, 0, 16#ee#), "link=transparent is no colour");
   end Test_Links;

   procedure Test_Cells is
   begin
      Section ("cellpadding, border, nowrap, valign");
      Lay_Out ("<table id=""t"" cellpadding=""5"" border=""2""><tbody><tr id=""r"" valign=""top"">"
               & "<td id=""a"">a</td><th id=""b"" nowrap valign=""Bottom"">b</th></tr></tbody>"
               & "<tr><td id=""c"" valign=""sideways"">c</td></tr></table>");
      Assert (Padding_Is ("a", Px (5)), "cellpadding pads a td, over the default sheet");
      Assert (Padding_Is ("b", Px (5)), "cellpadding pads a th");
      Assert (Border_Is ("t", 2, Outset), "border=2 is the table's outset border");
      Assert (Border_Is ("a", 1, Inset), "a bordered table's cells have 1px inset borders");
      Assert (Border_Is ("c", 1, Inset), "cells of rows outside a group too");
      Assert (VAlign_Is ("r", VA_Top), "tr valign=top");
      Assert (VAlign_Is ("b", VA_Bottom), "th valign=Bottom, any case");
      Assert (not Opt_Vertical_Align.Is_Set (Rules ("c").Vertical_Align),
              "an unknown valign is ignored");
      Assert (Opt_White_Space.Is_Set (Rules ("b").White_Space)
              and then Rules ("b").White_Space.Value = WS_Nowrap, "nowrap");
      Assert (not Opt_White_Space.Is_Set (Rules ("a").White_Space), "no nowrap");

      Lay_Out ("<table id=""t"" border=""0"" cellpadding=""-3""><tr><td id=""a"">a</td></tr></table>");
      Assert (No_Border ("t") and then No_Border ("a"), "border=0 draws none");
      Assert (Padding_Is ("a", Px (1)), "a negative cellpadding is ignored");

      Lay_Out ("<table id=""t"" border cellpadding=""x7""><tr><td id=""a"">a</td></tr></table>");
      Assert (Border_Is ("t", 1, Outset), "border without a number is 1px");
      Assert (Padding_Is ("a", Px (1)), "a cellpadding of no number is ignored");

      Lay_Out ("<table cellpadding=""0""><tr><td id=""a"">a"
               & "<table><tr><td id=""i"">inner</td></tr></table></td></tr></table>");
      Assert (Padding_Is ("a", Px (0)), "cellpadding=0");
      Assert (Padding_Is ("i", Px (1)), "a nested table's cells take their own table's");

      Lay_Out ("<style>td { padding: 9px; border: 3px solid red } td { vertical-align: middle }"
               & " td { white-space: normal }</style>"
               & "<table border=""1"" cellpadding=""5""><tr valign=""top"">"
               & "<td id=""a"" valign=""bottom"" nowrap>a</td></tr></table>");
      Assert (Padding_Is ("a", Px (9)), "a sheet's padding wins over cellpadding");
      Assert (Border_Is ("a", 3, Solid), "a sheet's border wins over border");
      Assert (VAlign_Is ("a", VA_Middle), "a sheet's vertical-align wins over valign");
      Assert (Rules ("a").White_Space.Value = WS_Normal, "a sheet's white-space wins");
   end Test_Cells;

   procedure Test_Sizes is
   begin
      Section ("width, height, hspace, vspace");
      Lay_Out ("<table id=""t"" width=""50%"" height=""0""><tr id=""r"" height=""30"">"
               & "<td id=""a"" width=""80"" height=""20"">a</td>"
               & "<td id=""z"" width=""0"">z</td><td id=""p"" width=""12.5%"">p</td>"
               & "<td id=""x"" width=""abc"">x</td></tr></table>"
               & "<img id=""i"" src=""none"" width=""0"" height=""10"" hspace=""4"" vspace=""6%"">"
               & "<hr id=""h"" width=""25%""><hr id=""h0"" width=""0"">");
      Assert (Width_Is ("t", Pct (50)), "table width=50%");
      Assert (Opt_Size.Is_Set (Rules ("t").Height)
              and then Rules ("t").Height.Value = Size (Px (0)), "table height=0 is zero");
      Assert (Opt_Size.Is_Set (Rules ("r").Height)
              and then Rules ("r").Height.Value = Size (Px (30)), "tr height");
      Assert (Width_Is ("a", Px (80)), "td width=80");
      Assert (Opt_Size.Is_Set (Rules ("a").Height)
              and then Rules ("a").Height.Value = Size (Px (20)), "td height");
      Assert (not Opt_Size.Is_Set (Rules ("z").Width), "td width=0 is ignored");
      Assert (Width_Is ("p", Pct (12.5)), "td width=12.5%");
      Assert (not Opt_Size.Is_Set (Rules ("x").Width), "a width of no number is ignored");
      Assert (Width_Is ("i", Px (0)), "img width=0 is zero");
      declare
         R : constant Style_Rules := Rules ("i");
      begin
         Assert (Opt_Margin.Is_Set (R.Margin (Left)) and then Opt_Margin.Is_Set (R.Margin (Right))
                 and then R.Margin (Left).Value = Margin (Px (4))
                 and then R.Margin (Right).Value = Margin (Px (4)),
                 "hspace sets the left and right margins");
         Assert (R.Margin (Top).Value = Margin (Pct (6)) and then R.Margin (Bottom).Value = Margin (Pct (6)),
                 "vspace sets the top and bottom margins");
      end;
      Assert (Width_Is ("h", Pct (25)), "hr width");
      Assert (Width_Is ("h0", Px (0)), "hr width=0 is zero");
      Lay_Out ("<table><tbody id=""g"" height=""40""><tr><td id=""a"" height=""0"">a</td>"
               & "</tr></tbody></table>");
      Assert (Opt_Size.Is_Set (Rules ("g").Height)
              and then Rules ("g").Height.Value = Size (Px (40)), "tbody height");
      Assert (not Opt_Size.Is_Set (Rules ("a").Height), "td height=0 is ignored");

      Lay_Out ("<style>table { width: 200px } img { margin: 1px }</style>"
               & "<table id=""t"" width=""50%""><tr><td>a</td></tr></table>"
               & "<img id=""i"" src=""none"" hspace=""4"">");
      Assert (Width_Is ("t", Px (200)), "a sheet's width wins over width");
      Assert (Rules ("i").Margin (Left).Value = Margin (Px (1)), "a sheet's margin wins over hspace");
   end Test_Sizes;

   procedure Test_Align is
   begin
      Section ("align");
      Lay_Out ("<table width=""100%""><tr id=""r"" align=""right"">"
               & "<td id=""a"">Rcell</td><th id=""b"" align=""left"">Lhead</th>"
               & "<td id=""c"" align=""middle"">Mcell</td><td id=""d"" align=""absmiddle"">x</td>"
               & "<td id=""e"" align=""justify"">j</td><td id=""f"" align=""top"">t</td>"
               & "</tr></table>");
      Assert (Align_Is ("r", Text_Right), "tr align=right");
      Assert (not Opt_Text_Align.Is_Set (Rules ("a").Text_Align), "a td inherits its row's");
      Assert (Align_Is ("b", Text_Left), "th align=left wins over the default sheet's center");
      Assert (Align_Is ("c", Text_Center), "td align=middle");
      Assert (Align_Is ("d", Text_Center), "td align=absmiddle");
      Assert (Align_Is ("e", Text_Justify), "td align=justify");
      Assert (not Opt_Text_Align.Is_Set (Rules ("f").Text_Align), "td align=top is ignored");

      Lay_Out ("<div id=""d"" align=""CENTER"">x</div><div id=""m"" align=""middle"">m</div>"
               & "<p id=""p"" align=""right"">p</p><p id=""q"" align=""middle"">q</p>"
               & "<h2 id=""h"" align=""center"">h</h2><span id=""s"" align=""center"">s</span>");
      Assert (Align_Is ("d", Text_Center), "div align=CENTER");
      Assert (Align_Is ("m", Text_Center), "div align=middle");
      Assert (Align_Is ("p", Text_Right), "p align=right");
      Assert (not Opt_Text_Align.Is_Set (Rules ("q").Text_Align), "p align=middle is ignored");
      Assert (Align_Is ("h", Text_Center), "h2 align=center");
      Assert (not Opt_Text_Align.Is_Set (Rules ("s").Text_Align), "span takes no align");

      --  Tables: align floats or centres them.
      Lay_Out ("<table id=""l"" align=""left""><tr><td>L</td></tr></table>"
               & "<table id=""r"" align=""right""><tr><td>R</td></tr></table>"
               & "<p style=""clear: both"">after</p>"
               & "<table id=""c"" align=""center""><tr><td>Middle</td></tr></table>");
      Assert (Opt_Float.Is_Set (Rules ("l").Float_Mode)
              and then Rules ("l").Float_Mode.Value = Float_Left, "table align=left floats left");
      Assert (Rules ("r").Float_Mode.Value = Float_Right, "table align=right floats right");
      Assert (Rules ("c").Margin (Left).Value = Auto_Margin
              and then Rules ("c").Margin (Right).Value = Auto_Margin,
              "table align=center has auto side margins");
      Assert (Box_Of ("R").X > 600.0, "the right table sits at the right");
      Assert (abs (Box_Of ("Middle").X + Box_Of ("Middle").Width / 2.0 - 320.0) < 2.0,
              "the centred table is centred");

      --  Images: align floats or sets vertical-align.
      Lay_Out ("<p><img id=""l"" src=""a"" align=""left""><img id=""t"" src=""b"" align=""top"">"
               & "<img id=""m"" src=""c"" align=""absmiddle""><img id=""b"" src=""d"" align=""bottom"">"
               & "<img id=""x"" src=""e"" align=""texttop""><img id=""n"" src=""f"" align=""nowhere""></p>");
      Assert (Rules ("l").Float_Mode.Value = Float_Left, "img align=left floats");
      Assert (VAlign_Is ("t", VA_Top), "img align=top");
      Assert (VAlign_Is ("m", VA_Middle), "img align=absmiddle");
      Assert (VAlign_Is ("b", VA_Bottom), "img align=bottom");
      Assert (VAlign_Is ("x", VA_Text_Top), "img align=texttop");
      Assert (not Opt_Vertical_Align.Is_Set (Rules ("n").Vertical_Align)
              and then not Opt_Float.Is_Set (Rules ("n").Float_Mode), "img align=nowhere is ignored");

      Lay_Out ("<style>td { text-align: left } table { float: none; margin: 0 }</style>"
               & "<table id=""t"" align=""right""><tr><td id=""a"" align=""right"">a</td></tr></table>");
      Assert (Align_Is ("a", Text_Left), "a sheet's text-align wins over align");
      Assert (Rules ("t").Float_Mode.Value = Float_None, "a sheet's float wins over align");
   end Test_Align;

   --  center and align on div and table parts place their descendants'
   --  narrower boxes.
   procedure Test_Descendants is
      function Centre (Needle : String) return Adi.Core.Pixel_Type is
        (Box_Of (Needle).X + Box_Of (Needle).Width / 2.0);
   begin
      Section ("aligning descendants");
      Lay_Out ("<center><table><tr><td>Centred</td></tr></table></center>"
               & "<center><div><table><tr><td>Deep</td></tr></table></div></center>"
               & "<div align=""right""><table><tr><td>Righted</td></tr></table></div>"
               & "<div align=""center""><div style=""width: 200px; text-align: left"">Block</div></div>"
               & "<div align=""center""><div style=""width: 200px; margin-left: auto"">Auto</div></div>"
               & "<div align=""center""><table align=""left""><tr><td>Own</td></tr></table></div>"
               & "<p align=""center"" style=""clear: both""><span style=""display: block; width: 100px; text-align: left"">Para</span></p>"
               & "<table width=""100%""><tr><td align=""center"">"
               & "<table><tr><td>InCell</td></tr></table></td></tr></table>"
               & "<div align=""center""><div align=""left""><table><tr><td>Inner</td></tr></table></div></div>"
               & "<center><hr id=""h"" width=""100""></center>"
               & "<div><table><tr><td>Plain</td></tr></table></div>");
      Assert (abs (Centre ("Centred") - 320.0) < 2.0, "center centres a table");
      Assert (abs (Centre ("Deep") - 320.0) < 2.0, "and one deeper inside it");
      Assert (Box_Of ("Righted").X + Box_Of ("Righted").Width > 630.0,
              "div align=right puts a table at the right");
      Assert (abs (Box_Of ("Block").X - 220.0) < 2.0, "div align=center centres a narrow block");
      Assert (Box_Of ("Auto").X > 430.0, "auto margins are the box's own");
      Assert (Box_Of ("Own").X < 10.0, "a table's own align wins");
      Assert (Box_Of ("Para").X < 10.0, "p align is text-align only");
      Assert (abs (Centre ("InCell") - 320.0) < 2.0, "td align=center centres a table in it");
      Assert (Box_Of ("Inner").X < 10.0, "the nearest aligning ancestor wins");
      Assert (Box_Of ("Plain").X < 10.0, "without one, a table sits at the left");

      --  The alignment travels with text-align: one of a box's own ends
      --  it, the quirks-mode table's among them.
      HV.Set_Quirks_Detection (W, True);
      Lay_Out ("<center><div style=""text-align: left""><table><tr><td>Reset</td></tr></table></div>"
               & "<table width=""50%""><tr><td><table><tr><td>Nested</td></tr></table>"
               & "</td></tr></table></center>");
      Assert (Box_Of ("Reset").X < 10.0, "a text-align of its own ends the alignment");
      --  At the outer table's left, 160, past two cells' 1px padding.
      Assert (abs (Box_Of ("Nested").X - 162.0) < 1.0,
              "quirks: a table in a centred table's cell sits at the cell's left");
      Lay_Out ("<!DOCTYPE html><center><table width=""50%""><tr><td>"
               & "<table><tr><td>Nested</td></tr></table></td></tr></table></center>");
      Assert (abs (Centre ("Nested") - 320.0) < 2.0,
              "standards: a table in a centred table's cell is centred");
      HV.Set_Quirks_Detection (W, False);
      Lay_Out ("<center><table width=""50%""><tr><td>"
               & "<table><tr><td>Nested</td></tr></table></td></tr></table></center>");
      Assert (abs (Centre ("Nested") - 320.0) < 2.0,
              "without detection, no doctype: centred as in standards mode");

      --  A rule's text-align overrides the element's own alignment.
      Lay_Out ("<div align=""center"" style=""text-align: left"">"
               & "<table><tr><td>Overridden</td></tr></table></div>"
               & "<style>center { text-align: right }</style>"
               & "<center><table><tr><td>Recentred</td></tr></table></center>"
               & "<div align=""center"" style=""text-align: center"">"
               & "<table><tr><td>Restated</td></tr></table></div>");
      Assert (Box_Of ("Overridden").X < 10.0, "div align=center under text-align: left");
      Assert (Box_Of ("Recentred").X < 10.0, "center under a sheet's text-align");
      Assert (Box_Of ("Restated").X < 10.0, "a text-align of the author's is not align");
      Lay_Out ("<center><table><tr><td>Defaulted</td></tr></table></center>",
               Default => Default_Sheet & " center { text-align: center }");
      Assert (abs (Centre ("Defaulted") - 320.0) < 2.0,
              "a default sheet's text-align on center leaves its alignment");
   end Test_Descendants;

   procedure Test_Font is
      function Size_Is (Id : String; Px_Size : Natural) return Boolean is
         S : constant Style_Rules := Rules (Id);
      begin
         return Opt_Font_Size.Is_Set (S.Font_Size) and then S.Font_Size.Value = Px (Px_Size);
      end Size_Is;
   begin
      Section ("font");
      Lay_Out ("<font id=""a"" color=""#123456"" face=""Georgia, serif"" size=""1"">a</font>"
               & "<font id=""b"" size=""+1"">b</font><font id=""c"" size=""-2"">c</font>"
               & "<font id=""d"" size=""9"">d</font><font id=""e"" size=""-9"">e</font>"
               & "<font id=""f"" size=""3"">f</font><font id=""g"" size=""  5x"">g</font>"
               & "<font id=""h"" size=""x"">h</font><font id=""i"" size="""" face="""">i</font>"
               & "<font id=""j"" size=""+"">j</font><font id=""k"" color=""transparent"">k</font>");
      Assert (Color_Is ("a", 16#12#, 16#34#, 16#56#), "font color");
      Assert (Opt_Font.Is_Set (Rules ("a").Font_Family), "font face");
      Assert (Size_Is ("a", 10), "size=1 is x-small");
      Assert (Size_Is ("b", 18), "size=+1 is large");
      Assert (Size_Is ("c", 10), "size=-2 is x-small");
      Assert (Size_Is ("d", 48), "size=9 is xxx-large");
      Assert (Size_Is ("e", 10), "size=-9 is x-small");
      Assert (Size_Is ("f", 16), "size=3 is medium");
      Assert (Size_Is ("g", 24), "size=""  5x"" is x-large");
      Assert (not Opt_Font_Size.Is_Set (Rules ("h").Font_Size), "size=x is ignored");
      Assert (not Opt_Font_Size.Is_Set (Rules ("i").Font_Size)
              and then not Opt_Font.Is_Set (Rules ("i").Font_Family), "empty size and face");
      Assert (not Opt_Font_Size.Is_Set (Rules ("j").Font_Size), "size=+ is ignored");
      Assert (not Opt_Text_Color.Is_Set (Rules ("k").Color), "color=transparent is ignored");

      Lay_Out ("<style>font { color: #00ff00; font-size: 12px }</style>"
               & "<font id=""a"" color=""red"" size=""7"">a</font>");
      Assert (Color_Is ("a", 0, 255, 0), "a sheet's color wins over font color");
      Assert (Size_Is ("a", 12), "a sheet's font-size wins over font size");
   end Test_Font;

   --  Cells inherit vertical-align from their row, which inherits it
   --  from its group; a row directly in a table, and a group, are middle.
   procedure Test_Valign is
      function Top_Of (Needle : String) return Adi.Core.Pixel_Type is (Box_Of (Needle).Y);
   begin
      Section ("valign inherited");
      Lay_Out ("<table><tbody valign=""top""><tr><td id=""a"">A</td>"
               & "<td>1<br>2<br>3</td></tr></tbody></table>");
      Assert (Top_Of ("A") < 5.0, "a cell takes tbody valign=top");
      Lay_Out ("<table><thead valign=""bottom""><tr><td>B</td><td>1<br>2<br>3</td></tr></thead>"
               & "<tfoot valign=""top""><tr><td>F</td><td>4<br>5<br>6</td></tr></tfoot></table>");
      Assert (Top_Of ("B") > Top_Of ("1") + 30.0, "a cell takes thead valign=bottom");
      Assert (abs (Top_Of ("F") - Top_Of ("4")) < 1.0, "a cell takes tfoot valign=top");
      Lay_Out ("<table><tbody valign=""top""><tr valign=""bottom""><td>R</td>"
               & "<td>1<br>2<br>3</td></tr></tbody></table>");
      Assert (Top_Of ("R") > Top_Of ("1") + 30.0, "a row's valign over its group's");
      Lay_Out ("<table><tr><td>M</td><td>1<br>2<br>3</td></tr></table>"
               & "<table><tbody><tr><td>N</td><td>4<br>5<br>6</td></tr></tbody></table>");
      Assert (Top_Of ("M") > Top_Of ("1") + 10.0 and then Top_Of ("M") < Top_Of ("3"),
              "a row in a table is middle");
      Assert (Top_Of ("N") > Top_Of ("4") + 10.0 and then Top_Of ("N") < Top_Of ("6"),
              "a row in a group takes the group's middle");
      Lay_Out ("<style>tbody { vertical-align: top }</style>"
               & "<table><tbody><tr><td>S</td><td>1<br>2<br>3</td></tr></tbody></table>");
      Assert (abs (Top_Of ("S") - Top_Of ("1")) < 1.0, "a sheet's tbody vertical-align reaches cells");
   end Test_Valign;

   --  The default sheet stands below the hints and the document's rules
   --  whatever its rules' specificity, closed at its end.
   procedure Test_Default_Sheet is
   begin
      Section ("default sheet origin");
      Lay_Out ("<style>td { color: #0000ff }</style>"
               & "<table class=""t""><tr><td id=""a"" class=""c"">a</td></tr></table>"
               & "<p id=""p"">p</p>",
               Default => "table.t td.c { color: #ff0000 } #p { color: #ff0000 } p { color: #00ff00 }");
      Assert (Color_Is ("a", 0, 0, 255), "a document rule wins over a more specific default one");
      Assert (Color_Is ("p", 255, 0, 0), "among the default sheet's, specificity decides");
      Lay_Out ("<style>p { color: #0000ff !important }</style><p id=""p"">p</p>",
               Default => "p { color: #ff0000 !important }");
      Assert (Color_Is ("p", 255, 0, 0), "a default !important wins over a document one");

      Lay_Out ("<style>.x { color: #010203 }</style>"
               & "<table cellpadding=""5""><tr><td id=""a"">a</td></tr></table><p id=""x"" class=""x"">x</p>",
               Default => "p { color: #ff0000 } td { padding: 3px");
      Assert (Color_Is ("x", 1, 2, 3), "a default sheet left open swallows no page rule");
      Assert (Padding_Is ("a", Px (5)), "and stays below the hints");
      Lay_Out ("<style>.x { color: #010203 }</style><p id=""x"" class=""x"">x</p>",
               Default => "p { color: #ff0000 } /* never closed");
      Assert (Color_Is ("x", 1, 2, 3), "a default sheet ending in a comment swallows no page rule");
      Lay_Out ("<style>.x { color: #010203 }</style>"
               & "<table cellpadding=""5""><tr><td id=""a"">a</td></tr></table><p id=""x"" class=""x"">x</p>",
               Default => "@media (min-width: 10px) { td { padding: 2px } p.x { color: #ff0000 } }"
                          & " @media (max-width: 10px) { p { color: #00ff00 } }");
      Assert (Padding_Is ("a", Px (5)), "a default @media rule stays below the hints");
      Assert (Color_Is ("x", 1, 2, 3), "and below the document's rules");
      HV.Set_HTML (W, "<p id=""x"" class=""x"">x</p>");
      Adi.Widget.Build_Items (+W);
      Assert (Color_Is ("x", 255, 0, 0), "the default @media rule applies again without the page's");
   end Test_Default_Sheet;

   procedure Test_Custom_Origin is
   begin
      Section ("custom properties by origin");
      Lay_Out ("<style>html { --gap: 8px } p { padding: var(--gap) }</style><p id=""p"">p</p>",
               Default => ":root { --gap: 4px }");
      Assert (Padding_Is ("p", Px (8)), "a document custom property wins over a more specific default one");
      Lay_Out ("<style>html { --gap: 8px !important } p { padding: var(--gap) }</style><p id=""p"">p</p>",
               Default => ":root { --gap: 4px !important }");
      Assert (Padding_Is ("p", Px (4)), "a default !important custom property wins over a document one");
   end Test_Custom_Origin;

   procedure Test_Quirks_Nowrap is
   begin
      Section ("quirks nowrap");
      HV.Set_Quirks_Detection (W, True);
      Lay_Out ("<table><tr><td id=""a"" nowrap width=""100"">a</td><td id=""b"" nowrap width=""50%"">b</td>"
               & "<td id=""c"" nowrap>c</td></tr></table>");
      Assert (Rules ("a").White_Space.Value = WS_Normal, "quirks: nowrap with a pixel width is normal");
      Assert (Rules ("b").White_Space.Value = WS_Nowrap, "quirks: nowrap with a percentage stays");
      Assert (Rules ("c").White_Space.Value = WS_Nowrap, "quirks: nowrap alone stays");
      Lay_Out ("<!DOCTYPE html><table><tr><td id=""a"" nowrap width=""100"">a</td></tr></table>");
      Assert (Rules ("a").White_Space.Value = WS_Nowrap, "standards: nowrap with a width stays");
      HV.Set_Quirks_Detection (W, False);
   end Test_Quirks_Nowrap;

   --  The same attributes in standards mode: hints are no quirk.
   procedure Test_Standards is
   begin
      Section ("standards mode");
      Lay_Out ("<!DOCTYPE html><table id=""t"" bgcolor=""#ff6600"" cellpadding=""3"" align=""center"">"
               & "<tr><td id=""a"" align=""right"">a</td></tr></table>");
      Assert (Background_Is ("t", 255, 102, 0), "standards: bgcolor");
      Assert (Padding_Is ("a", Px (3)), "standards: cellpadding");
      Assert (Align_Is ("a", Text_Right), "standards: align");
   end Test_Standards;

begin
   Start_Suite ("Html_View presentational attributes");
   --  Made before Start_Suite set the tests' policy.
   HV.Set_Failure_Policy (W, HV.Propagate);
   Test_Legacy_Colors;
   Test_Backgrounds;
   Test_Links;
   Test_Cells;
   Test_Sizes;
   Test_Align;
   Test_Descendants;
   Test_Font;
   Test_Valign;
   Test_Default_Sheet;
   Test_Custom_Origin;
   Test_Canvas;
   Test_Quirks_Nowrap;
   Test_Standards;
   Finish;
end Html_View_Attributes_Test;
