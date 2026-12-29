pragma Ada_2022;

with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Calendar;
with Adi.Bidi; use type Adi.Bidi.Shaping;
with Adi.Core;              use Adi.Core;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Font;
with Adi.Layout_Util;
with Adi.Resolved_Styles;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support;          use Test_Support;

--  The dir attribute, :dir(), bdo and bdi, and documents laid out right
--  to left: lines from the right, start and end alignment, list
--  markers, table and grid columns, and boxes over-constrained in an
--  rtl block. Hebrew is set in the vendored Noto Sans Hebrew.
procedure Html_View_Rtl_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Widget.Item_Kind;
   use type Adi.Widget.Part_Kind;

   W : HV.Html_View_Handle;

   Width : constant Pixel_Type := 400.0;

   type Code_Points is array (Positive range <>) of Natural;

   --  Codes in UTF-8.
   function U (Codes : Code_Points) return String is
      function Enc (C : Natural) return String is
        (if C < 16#80# then [Character'Val (C)]
         else [Character'Val (16#C0# + C / 64), Character'Val (16#80# + C mod 64)]);
   begin
      if Codes'Length = 0 then
         return "";
      end if;
      return Enc (Codes (Codes'First)) & U (Codes (Codes'First + 1 .. Codes'Last));
   end U;

   Alef  : constant String := U ([16#5D0#, 16#5DC#, 16#5E3#]);           --  alef
   Bet   : constant String := U ([16#5D1#, 16#5D9#, 16#5EA#]);           --  bet
   Gimel : constant String := U ([16#5D2#, 16#5D9#, 16#5DE#, 16#5DC#]);  --  gimel

   Sheet : constant String :=
     "<style>body { margin: 0; font-family: ""Noto Sans Hebrew""; }"
     & " p, ul, ol, table { margin: 0; }"
     & " ul { padding: 0px 30px 0px 0px; }"
     & " .lat { font-family: ""Open Sans""; }</style>";

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, Sheet & HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => Width, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   function Rules (Id : String) return Style_Rules is
      Found : Boolean;
      R     : constant Style_Rules := T.Element_Rules (W, Id, Found);
   begin
      Assert (Found, "element #" & Id & " has a cascade");
      return R;
   end Rules;

   function Direction_Of (Id : String) return Opt_Direction.Optional is (Rules (Id).Direction);

   function Is_RTL (Id : String) return Boolean is
     (Opt_Direction.Is_Set (Direction_Of (Id)) and then Direction_Of (Id).Value = Dir_RTL);
   function Is_LTR (Id : String) return Boolean is
     (Opt_Direction.Is_Set (Direction_Of (Id)) and then Direction_Of (Id).Value = Dir_LTR);

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   --  The document text item reading Needle, a leading space aside; 0
   --  for none.
   function Text_Item (Needle : String) return Natural is
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := T.Document_Item (W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item
              and then Trim (To_String (It.Text_Content)) = Needle
            then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Text_Item;

   function Geometry_Of (Needle : String) return Rectangle is
     (if Text_Item (Needle) = 0 then (-1.0, -1.0, 0.0, 0.0)
      else T.Document_Item (W, Text_Item (Needle)).Geometry);

   function Right_Of (Needle : String) return Pixel_Type is
     (Geometry_Of (Needle).X + Geometry_Of (Needle).Width);

   function Item_Style (Needle : String) return Resolved_Style is
     (Adi.Resolved_Styles.Value (T.Document_Item (W, Text_Item (Needle)).Style_Override));

   --  Whether the text item reading Needle comes out right-to-left: shaped
   --  so by its owner, or by its style as the renderer reads it.
   function Shaped_RTL (Needle : String) return Boolean is
      It : constant Adi.Widget.Item := T.Document_Item (W, Text_Item (Needle));
   begin
      case It.Shaping is
         when Adi.Bidi.Shape_RTL => return True;
         when Adi.Bidi.Shape_LTR => return False;
         when Adi.Bidi.Shape_Default =>
            return Adi.Bidi.Is_Shaped_RTL
              (To_String (It.Text_Content), Item_Style (Needle).Direction,
               Item_Style (Needle).Unicode_Bidi);
      end case;
   end Shaped_RTL;

   function Image_X (N : Positive) return Pixel_Type is
      Seen : Natural := 0;
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         if T.Document_Item (W, I).Kind = Adi.Widget.Image_Item then
            Seen := Seen + 1;
            if Seen = N then
               return T.Document_Item (W, I).Geometry.X;
            end if;
         end if;
      end loop;
      return -1.0;
   end Image_X;

   function Near (A, B : Pixel_Type) return Boolean is (abs (A - B) < 0.5);

   procedure Test_Attribute is
   begin
      Section ("the dir attribute");
      Lay_Out ("<p id=""a"" dir=""rtl"">x</p><p id=""b"" dir=""RTL"">x</p>"
               & "<p id=""c"" dir=""sideways"">x</p><p id=""d"" dir=""ltr"">x</p>"
               & "<div dir=""rtl""><p id=""e"">x</p></div>"
               & "<p id=""f"" dir=""auto"">12 " & Alef & "</p>"
               & "<p id=""g"" dir=""auto"">12 abc</p>"
               & "<p id=""h"" dir=""auto"">12</p>"
               & "<div id=""i"" dir=""auto""><span dir=""ltr"">abc</span>" & Alef & "</div>"
               & "<div id=""j"" dir=""auto""><script>abc</script><bdi>abc</bdi>" & Bet & "</div>"
               & "<bdo id=""k"" dir=""rtl"">abc</bdo><bdi id=""l"">" & Alef & "</bdi>"
               & "<bdo id=""m"">abc</bdo>");
      Assert (Is_RTL ("a") and then Is_RTL ("b"), "rtl, in any case");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("c")), "an unknown value gives no hint");
      Assert (Is_LTR ("d"), "ltr");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("e")),
              "an element without dir has no hint of its own");
      Assert (Is_RTL ("f"), "auto: the first strong character is Hebrew");
      Assert (Is_LTR ("g") and then Is_LTR ("h"), "auto: Latin first, or none, is ltr");
      Assert (Is_RTL ("i"), "auto passes over a descendant with its own dir");
      Assert (Is_RTL ("j"), "auto passes over script and bdi");
      Assert (Is_RTL ("k") and then Opt_Unicode_Bidi.Is_Set (Rules ("k").Unicode_Bidi)
                and then Rules ("k").Unicode_Bidi.Value = Bidi_Isolate_Override,
              "bdo: its direction, isolate-override");
      Assert (Is_RTL ("l") and then Rules ("l").Unicode_Bidi.Value = Bidi_Isolate,
              "bdi: auto, isolate");
      Assert (Rules ("a").Unicode_Bidi.Value = Bidi_Isolate,
              "an element with dir isolates");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("m"))
                and then Rules ("m").Unicode_Bidi.Value = Bidi_Isolate_Override,
              "bdo without dir overrides in its inherited direction");

      Lay_Out ("<p id=""n"" style=""direction: ltr"" dir=""rtl"">x</p>");
      Assert (Is_LTR ("n"), "the style attribute beats the hint");

      Section ("html's and body's dir");
      Lay_Out ("<html id=""h"" dir=""rtl""><body><p id=""a"">x</p></body></html>");
      Assert (Is_RTL ("h") and then not Opt_Direction.Is_Set (Direction_Of ("")),
              "html dir=rtl: html's own, which body inherits");
      Lay_Out ("<html id=""h""><body dir=""rtl""><p id=""a"">x</p></body></html>");
      Assert (Is_RTL ("") and then not Opt_Direction.Is_Set (Direction_Of ("h")), "body dir=rtl: body's own");
      Lay_Out ("<html id=""h"" dir=""ltr""><body dir=""rtl""><p id=""a"">x</p></body></html>");
      Assert (Is_LTR ("h") and then Is_RTL (""), "each takes its own");
      Lay_Out ("<p id=""a"">x</p>");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("")), "without either, no hint");
      --  html lays body out in body's direction (CSS Writing Modes 3, 8).
      Lay_Out ("<html dir=""ltr""><body dir=""rtl"" style=""width: 100px; margin: 0"">"
               & "<p style=""margin: 0"">bodyword</p></body></html>");
      Assert (Near (Right_Of ("bodyword"), Width), "an rtl body sits at the right of html");
   end Test_Attribute;

   procedure Test_Selector is
      function Color_Of (Id : String) return Color_Value is (Rules (Id).Color.Value);
   begin
      Section (":dir()");
      Lay_Out ("<style>p:dir(rtl) { color: #ff0000 } p:dir(ltr) { color: #0000ff }"
               & " p:dir(foo) { background-color: #00ff00 }"
               & " [dir=rtl] > p { font-weight: bold }</style>"
               & "<div dir=""rtl""><p id=""a"">x</p><p id=""b"" dir=""ltr"">x</p></div>"
               & "<p id=""c"">x</p><p id=""d"" dir=""auto"">" & Alef & "</p>"
               & "<html-root dir=""rtl""><div><p id=""e"">x</p></div></html-root>");
      Assert (Color_Of ("a") = RGB (255, 0, 0), ":dir(rtl) matches by inheritance");
      Assert (Color_Of ("b") = RGB (0, 0, 255), ":dir(ltr) matches an ltr child");
      Assert (Color_Of ("c") = RGB (0, 0, 255), "a document is ltr by default");
      Assert (Color_Of ("d") = RGB (255, 0, 0), "auto resolves for :dir()");
      Assert (Color_Of ("e") = RGB (255, 0, 0), "any ancestor's dir reaches it");
      Assert (not Opt_Bg_Color.Is_Set (Rules ("a").Background_Color),
              ":dir() of another value matches nothing");
      Assert (Opt_Font_Weight.Is_Set (Rules ("a").Font_Weight),
              "[dir=rtl] still matches the attribute");
   end Test_Selector;

   procedure Test_Lines is
      Line_W : Pixel_Type;
   begin
      Section ("rtl lines");
      Lay_Out ("<div dir=""rtl""><p>" & Alef & " " & Bet & " " & Gimel & "</p>"
               & "<p style=""text-align: end"">" & Bet & "</p>"
               & "<p style=""text-align: left"">" & Gimel & "</p></div>");
      Assert (Near (Right_Of (Alef), Width), "the first word at the right edge");
      Assert (Geometry_Of (Bet).X < Geometry_Of (Alef).X
                and then Geometry_Of (Gimel).X < Geometry_Of (Bet).X,
              "each word left of the one before");
      Assert (Shaped_RTL (Alef), "the runs are rtl");
      Line_W := Right_Of (Alef) - Geometry_Of (Gimel).X;
      Assert (Line_W > 0.0 and then Line_W < Width, "the line is narrower than the block");

      Lay_Out ("<p>" & Alef & " " & Bet & "</p>");
      Assert (Near (Geometry_Of (Bet).X, 0.0) and then Geometry_Of (Alef).X > Geometry_Of (Bet).X,
              "Hebrew words in an ltr line read right to left, from the line's start");
      Assert (T.Document_Item (W, Text_Item (Bet)).Text_Offset_X = 0.0
                and then Shaped_RTL (Bet),
              "a Hebrew word and its leading space are one rtl run");

      Lay_Out ("<div dir=""rtl""><p>" & Alef & " <span class=""lat"">abc</span></p></div>");
      Assert (Geometry_Of ("abc").X < Geometry_Of (Alef).X, "a Latin word left of the Hebrew");
      Assert (T.Document_Item (W, Text_Item ("abc")).Text_Offset_X = 0.0
                and then not Shaped_RTL ("abc"),
              "a Latin word in an rtl line is an ltr run of its own");
      Assert (Right_Of ("abc") < Geometry_Of (Alef).X - 1.0,
              "its leading space, at the paragraph's level, between it and the Hebrew");

      Section ("rtl alignment");
      Lay_Out ("<div dir=""rtl""><p id=""a"" style=""text-align: end"">" & Alef & "</p>"
               & "<p style=""text-align: left"">" & Bet & "</p>"
               & "<p style=""text-align: right"">" & Gimel & "</p></div>");
      Assert (Near (Geometry_Of (Alef).X, 0.0), "end is the left");
      Assert (Near (Geometry_Of (Bet).X, 0.0), "left stays left");
      Assert (Near (Right_Of (Gimel), Width), "right stays right");
   end Test_Lines;

   procedure Test_Blocks is
   begin
      Section ("rtl lists");
      Lay_Out ("<ul dir=""rtl""><li>" & Alef & "</li></ul>");
      Assert (Image_X (1) > Right_Of (Alef), "the marker right of the item's text");
      Assert (Image_X (1) < Width - 0.5, "inside the list's padding");
      Lay_Out ("<ul><li>" & Alef & "</li></ul>");
      Assert (Image_X (1) < Geometry_Of (Alef).X, "ltr: the marker left of the text");
      Lay_Out ("<ol dir=""rtl"" style=""font-family: 'Open Sans'""><li>abc</li></ol>");
      Assert (Text_Item (".1") > 0, "rtl: the full stop left of the number");
      Assert (Geometry_Of (".1").X > Right_Of ("abc"), "and the marker at the right");

      Section ("rtl tables");
      Lay_Out ("<table dir=""rtl""><tr><td>" & Alef & "</td><td>" & Bet & "</td></tr>"
               & "<tr><td colspan=""2"">" & Gimel & "</td></tr></table>");
      Assert (Geometry_Of (Alef).X > Geometry_Of (Bet).X, "column 1 at the right");
      Assert (Near (Right_Of (Gimel), Right_Of (Alef)), "a spanning cell starts at the right");

      Section ("boxes in an rtl block");
      Lay_Out ("<div dir=""rtl""><div style=""width: 100px"">" & Alef & "</div>"
               & "<div style=""width: 100px; margin: 0 auto"">" & Bet & "</div>"
               & "<div style=""float: left; width: 50px"">" & Gimel & "</div></div>");
      Assert (Near (Right_Of (Alef), Width), "an over-constrained box sits at the right");
      Assert (Near (Right_Of (Bet), Width / 2.0 + 50.0), "auto margins still centre");
      Assert (Geometry_Of (Gimel).X < 50.0, "float: left stays at the left");

      Section ("rtl flex and grid");
      Lay_Out ("<div dir=""rtl"" style=""display: flex"">"
               & "<div>" & Alef & "</div><div>" & Bet & "</div></div>"
               & "<div dir=""rtl"" style=""display: grid; grid-template-columns: 100px 100px"">"
               & "<div>" & Gimel & "</div><div>abc</div></div>");
      Assert (Near (Right_Of (Alef), Width) and then Geometry_Of (Bet).X < Geometry_Of (Alef).X,
              "a flex row from the right");
      Assert (Near (Right_Of (Gimel), Width), "grid column 1 at the right");
      Assert (Right_Of ("abc") <= Width - 100.0 + 0.5, "grid column 2 left of it");

      Section ("bdo");
      Lay_Out ("<p dir=""rtl""><bdo dir=""ltr"">" & Alef & "</bdo></p>");
      Assert (not Shaped_RTL (Alef),
              "a bdo's text is overridden in its direction");
   end Test_Blocks;

   --  The panels drawing inline boxes with a left or right border: what
   --  they are drawn with, in document order.
   type Box_Panel is record
      X, Width, Left, Right : Pixel_Type := 0.0;
   end record;
   type Box_Panels is array (1 .. 4) of Box_Panel;

   function Bordered_Panels (Count : out Natural) return Box_Panels is
      Result : Box_Panels;
   begin
      Count := 0;
      for I in 1 .. T.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := T.Document_Item (W, I);
         begin
            if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override then
               declare
                  S : constant Resolved_Style := Adi.Resolved_Styles.Value (It.Style_Override);
                  L, R : Pixel_Type := 0.0;
               begin
                  if S.Border_Width.Kind = Per_Edge then
                     L := Adi.Layout_Util.Length_To_Px (S.Border_Width.Edges (Left));
                     R := Adi.Layout_Util.Length_To_Px (S.Border_Width.Edges (Right));
                  end if;
                  if L + R > 0.0 and then Count < Result'Last then
                     Count := Count + 1;
                     Result (Count) := (It.Geometry.X, It.Geometry.Width, L, R);
                  end if;
               end;
            end if;
         end;
      end loop;
      return Result;
   end Bordered_Panels;

   procedure Test_Inline_Boxes is
      N : Natural;
      P : Box_Panels;
   begin
      Section ("inline boxes in rtl lines keep physical edges");
      Lay_Out ("<p dir=""rtl""><span style=""border-left: 4px solid #ff0000; padding-left: 12px"">"
               & Alef & "</span></p>");
      P := Bordered_Panels (N);
      Assert (N = 1, "one bordered fragment");
      Assert (Near (Right_Of (Alef), Width), "nothing reserved at the right: the text at the edge");
      Assert (N >= 1 and then Near (P (1).Left, 4.0) and then Near (P (1).Right, 0.0),
              "the border drawn at the left");
      Assert (N >= 1 and then Near (P (1).X + P (1).Width, Width), "the box reaches the right edge");
      Assert (N >= 1 and then Near (Geometry_Of (Alef).X - (P (1).X + 4.0), 12.0),
              "12px between the border and the text");

      Lay_Out ("<p dir=""rtl""><span style=""margin-left: 20px"">" & Alef & "</span>" & Bet & "</p>");
      Assert (Near (Right_Of (Alef), Width), "a left margin takes no room at the right");
      Assert (Near (Right_Of (Bet), Geometry_Of (Alef).X - 20.0),
              "a left margin stays at the left, between the box and what follows");

      Lay_Out ("<p dir=""rtl"" style=""width: 120px""><span style=""border-left: 4px solid #ff0000;"
               & " border-right: 2px solid #0000ff"">" & Alef & " " & Bet & " " & Gimel & " "
               & Alef & " " & Bet & " " & Gimel & "</span></p>");
      P := Bordered_Panels (N);
      Assert (N >= 2, "the box breaks across lines");
      Assert (N >= 2 and then Near (P (1).Right, 2.0) and then Near (P (1).Left, 0.0),
              "its first fragment holds its right edge, its start");
      Assert (N >= 2 and then Near (P (N).Left, 4.0) and then Near (P (N).Right, 0.0),
              "its last fragment holds its left edge, its end");
      Assert (N >= 2 and then Near (P (1).X + P (1).Width, 120.0),
              "the first fragment at the right of its line");
   end Test_Inline_Boxes;

   procedure Test_More_Rtl is
   begin
      Section ("over-constrained widths in rtl");
      Lay_Out ("<div dir=""rtl""><div style=""max-width: 100px"">" & Alef & "</div>"
               & "<div style=""min-width: 500px"">" & Bet & "</div></div>");
      Assert (Near (Right_Of (Alef), Width), "a max-width box sits at the right");
      Assert (Near (Right_Of (Bet), Width), "a box wider than its block reaches out at the left");

      Lay_Out ("<div dir=""rtl""><table border=""1""><tr><td>" & Alef & "</td></tr></table>"
               & "<div style=""width: fit-content"">" & Bet & "</div></div>");
      Assert (Geometry_Of (Alef).X > Width / 2.0 and then Right_Of (Alef) > Width - 10.0,
              "a shrink-wrapped table sits at the right");
      Assert (Near (Right_Of (Bet), Width), "a fit-content box sits at the right");

      Section ("inline images in rtl lines");
      Lay_Out ("<p dir=""rtl""><svg width=""10"" height=""10"" style=""margin-left: 20px;"
               & " margin-right: 5px""><rect width=""10"" height=""10""/></svg></p>"
               & "<p><svg width=""10"" height=""10"" style=""margin-left: 20px;"
               & " margin-right: 5px""><rect width=""10"" height=""10""/></svg></p>");
      Assert (Near (Image_X (1), Width - 15.0),
              "rtl: the image at the right edge, its right margin beside it");
      Assert (Near (Image_X (2), 20.0),
              "ltr: at the left edge after its left margin; an inline image's margins take room");

      Section ("rtl flex wrapping with a gap");
      Lay_Out ("<div dir=""rtl"" style=""display: flex; flex-wrap: wrap; gap: 10px"">"
               & "<div style=""width: 180px"">" & Alef & "</div>"
               & "<div style=""width: 180px"">" & Bet & "</div>"
               & "<div style=""width: 180px"">" & Gimel & "</div></div>");
      Assert (Near (Right_Of (Alef), Width), "the first item at the right");
      Assert (Near (Right_Of (Bet), Width - 190.0), "the second after it and the gap");
      Assert (Near (Right_Of (Gimel), Width) and then Geometry_Of (Gimel).Y > Geometry_Of (Alef).Y,
              "the third wraps to the right of the next line");

      Section ("rtl grid spans with a gap");
      Lay_Out ("<div dir=""rtl"" style=""display: grid; grid-template-columns: 50px 60px 70px;"
               & " column-gap: 10px"">"
               & "<div style=""grid-column: span 2"">" & Alef & "</div>"
               & "<div>" & Bet & "</div></div>");
      Assert (Near (Right_Of (Alef), Width), "the span starts at the right");
      Assert (Near (Right_Of (Bet), Width - 50.0 - 10.0 - 60.0 - 10.0),
              "column 3 after the span and its gaps");

      Section ("rtl tables with rowspan and cellspacing");
      Lay_Out ("<table dir=""rtl"" cellspacing=""5""><tr><td rowspan=""2"">" & Alef & "</td>"
               & "<td>" & Bet & "</td></tr><tr><td>" & Gimel & "</td></tr></table>");
      Assert (Right_Of (Alef) > Right_Of (Bet) + 5.0, "the spanning cell in column 1, at the right");
      Assert (Near (Right_Of (Bet), Right_Of (Gimel)), "both rows' second cells in column 2");
      Assert (Geometry_Of (Gimel).Y > Geometry_Of (Bet).Y, "on rows of their own");
      Assert (Near (Pixel_Type'Min (Geometry_Of (Bet).X, Geometry_Of (Gimel).X), 5.0),
              "the last column ends the spacing before the edge");

      Section ("an element's dir inside a line of the other direction");
      Lay_Out ("<p><span dir=""rtl"">" & Alef & " " & Bet & "</span></p>");
      Assert (Geometry_Of (Bet).X < Geometry_Of (Alef).X,
              "an rtl span in an ltr line reads right to left");
      Assert (Shaped_RTL (Alef), "its runs are rtl");
   end Test_More_Rtl;

   --  The nth panel item drawing Color, 0 for none.
   function Panel_With (Color : Color_Value; Nth : Positive := 1) return Natural is
      Seen : Natural := 0;
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := T.Document_Item (W, I);
         begin
            if It.Kind = Adi.Widget.Panel_Item and then It.Has_Style_Override
              and then Adi.Resolved_Styles.Value (It.Style_Override).Background_Color = Color
            then
               Seen := Seen + 1;
               if Seen = Nth then
                  return I;
               end if;
            end if;
         end;
      end loop;
      return 0;
   end Panel_With;

   function Panel_Geometry (Color : Color_Value; Nth : Positive := 1) return Rectangle is
     (if Panel_With (Color, Nth) = 0 then (-1.0, -1.0, 0.0, 0.0)
      else T.Document_Item (W, Panel_With (Color, Nth)).Geometry);

   --  With left and right both auto, an absolutely positioned box met
   --  in an rtl block is put by its right edge at that block's (CSS 2.1
   --  10.3.7): the direction of the block it would have been in decides,
   --  not its own.
   procedure Test_Static_Position is
   begin
      Section ("static position in an rtl block");
      declare
         Box : constant String :=
           "position: absolute; height: 20px; background: rgb(1, 2, 3)";
         procedure Expect (HTML, What : String; X, Box_W : Pixel_Type) is
            G : Rectangle;
         begin
            Lay_Out (HTML);
            G := Panel_Geometry (RGB (1, 2, 3));
            Assert (Near (G.X, X) and then Near (G.Width, Box_W),
                    What & ":" & G.X'Image & G.Width'Image);
         end Expect;
      begin
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<div style=""" & Box & "; width: 100px""></div></div>",
                 "at the right of its block", 300.0, 100.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<div style=""" & Box & "; width: 100px; margin: 0 5px""></div></div>",
                 "its right margin from there", 295.0, 100.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<div style=""padding-right: 30px""><div style=""" & Box
                 & "; width: 100px""></div></div></div>",
                 "at the right of the block it is in", 270.0, 100.0);
         Expect ("<div style=""position: relative; width: 400px""><div dir=""rtl"" style=""width: 200px"">"
                 & "<div style=""" & Box & "; width: 100px""></div></div></div>",
                 "that block's, not its containing block's", 100.0, 100.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<div dir=""ltr"" style=""" & Box & "; width: 100px""></div></div>",
                 "whatever its own direction", 300.0, 100.0);
         Expect ("<div style=""position: relative; width: 400px"">"
                 & "<div dir=""rtl"" style=""" & Box & "; width: 100px""></div></div>",
                 "an rtl box in an ltr block at the left", 0.0, 100.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<div style=""float: right; width: 50px; height: 50px""></div>"
                 & "<div style=""" & Box & "; width: 100px""></div></div>",
                 "past the floats", 300.0, 100.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px; display: flex"">"
                 & "<div>x</div><div style=""" & Box & "; width: 100px""></div></div>",
                 "in an rtl flex container", 300.0, 100.0);
         --  Inside an atomic inline, the static position moves with it
         --  as its line is aligned and reordered.
         Expect ("<div style=""position: relative; width: 400px; text-align: center"">"
                 & "<span dir=""rtl"" style=""display: inline-block; width: 100px"">"
                 & "<div style=""" & Box & "; width: 50px""></div>x</span></div>",
                 "in an rtl inline-block on a centred line", 200.0, 50.0);
         Expect ("<div style=""position: relative; width: 400px; text-align: right"">"
                 & "<span dir=""rtl"" style=""display: inline-block; width: 100px"">"
                 & "<div style=""" & Box & "; width: 50px""></div>x</span></div>",
                 "in an rtl inline-block on a right-aligned line", 350.0, 50.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<span style=""display: inline-block; width: 100px"">"
                 & "<div style=""" & Box & "; width: 50px""></div>x</span></div>",
                 "in an inline-block alone on an rtl line", 350.0, 50.0);
         Expect ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                 & "<span style=""display: inline-block; width: 100px"">a</span>"
                 & "<span style=""display: inline-block; width: 100px"">"
                 & "<div style=""" & Box & "; width: 50px""></div>x</span></div>",
                 "in the second inline-block of an rtl line", 250.0, 50.0);
         Expect ("<div style=""position: relative; width: 400px; text-align: center"">"
                 & "<div dir=""rtl"" style=""display: inline-flex; width: 100px"">"
                 & "<div style=""" & Box & "; width: 50px""></div></div></div>",
                 "in a centred rtl inline-flex", 200.0, 50.0);
         Lay_Out ("<div dir=""rtl"" style=""position: relative; width: 400px"">"
                  & "<div class=""lat"" style=""" & Box & """>shrink</div></div>");
         Assert (Near (Panel_Geometry (RGB (1, 2, 3)).X + Panel_Geometry (RGB (1, 2, 3)).Width, 400.0)
                 and then Panel_Geometry (RGB (1, 2, 3)).Width < 100.0,
                 "shrunk to fit, at the right");
      end;
   end Test_Static_Position;

   procedure Test_Bidi is
      Year : constant String := U ([16#5E9#, 16#5E0#, 16#5EA#]);   --  shnat
   begin
      Section ("bidi: numbers and Latin in rtl");
      Lay_Out ("<p dir=""rtl"">" & Year & " 2024</p>");
      Assert (Text_Item ("2024") > 0, "the digits are one run");
      Assert (not Shaped_RTL ("2024"), "shaped left to right");
      Assert (Item_Style ("2024").Direction = Dir_RTL and then Item_Style ("2024").Unicode_Bidi = Bidi_Isolate,
              "the item's style is the author's, its shaping carried apart");
      Assert (Right_Of ("2024") < Geometry_Of (Year).X, "left of the word before them");
      Assert (Near (Right_Of (Year), Width), "the Hebrew word at the line's start");

      Lay_Out ("<p dir=""rtl"">" & Alef & " <span class=""lat"">one two three</span> " & Bet & "</p>");
      Assert (Geometry_Of ("one").X < Geometry_Of ("two").X
                and then Geometry_Of ("two").X < Geometry_Of ("three").X,
              "Latin words in an rtl line keep their order");
      Assert (Right_Of ("three") < Geometry_Of (Alef).X and then Right_Of (Bet) <= Geometry_Of ("one").X + 0.5,
              "between the Hebrew words before and after them");

      Lay_Out ("<p dir=""rtl"">" & Bet & "</p>");
      declare
         Alone : constant Pixel_Type := Geometry_Of (Bet).Width;
         Panel : Rectangle := (others => 0.0);
      begin
         Lay_Out ("<p dir=""rtl"">" & Alef & " " & Bet & "</p>");
         Assert (Geometry_Of (Bet).X + Alone < Geometry_Of (Alef).X - 2.0,
                 "a space between two Hebrew words");
         T.Select_Between (W, Bet, Bet);
         Adi.Widget.Build_Items (+W);
         for I in 1 .. Adi.Widget.Item_Count (+W) loop
            if Adi.Widget.Get_Item (+W, I).Part = Adi.Widget.Selected_Part then
               Panel := Adi.Widget.Get_Item (+W, I).Geometry;
            end if;
         end loop;
         Assert (Near (Panel.X, Geometry_Of (Bet).X) and then abs (Panel.Width - Alone) <= 1.0,
                 "the second one selected: highlighted without the space at its right");
      end;

      Section ("bidi: a span of the other direction");
      Lay_Out ("<p dir=""rtl"">" & Alef & " <span dir=""ltr"" class=""lat"">abc def</span> " & Bet & "</p>");
      Assert (Geometry_Of ("abc").X < Geometry_Of ("def").X, "an ltr span in rtl reads left to right");
      Assert (Right_Of (Bet) <= Geometry_Of ("abc").X + 0.5 and then Right_Of ("def") < Geometry_Of (Alef).X,
              "and sits where the rtl line puts it");
      Lay_Out ("<p class=""lat"">xyz <span dir=""rtl"" class=""he"">" & Alef & " " & Bet & "</span> uvw</p>");
      Assert (Right_Of ("xyz") < Geometry_Of (Bet).X and then Right_Of (Bet) <= Geometry_Of (Alef).X + 0.5
                and then Right_Of (Alef) <= Geometry_Of ("uvw").X + 0.5,
              "an rtl span in ltr reads right to left between its neighbours");

      Section ("bidi: bdi and bdo");
      Lay_Out ("<p class=""lat"">user " & "<span class=""he"">" & Alef & "</span>: 3 posts</p>");
      Assert (Geometry_Of ("3").X < Geometry_Of (Alef).X,
              "without isolation the number after a Hebrew name joins it");
      Lay_Out ("<p class=""lat"">user <bdi class=""he"">" & Alef & "</bdi>: 3 posts</p>");
      Assert (Geometry_Of ("3").X > Right_Of (Alef), "a bdi keeps it out");
      Lay_Out ("<p><bdo dir=""rtl"" class=""lat"">abc</bdo> def</p>");
      Assert (Shaped_RTL ("abc"), "bdo dir=rtl shapes Latin right to left");
      Lay_Out ("<p dir=""rtl""><bdo dir=""ltr"">" & Alef & "<span dir=""rtl"" class=""lat"">x<bdo dir=""ltr"">"
               & Bet & "</bdo></span></bdo></p>");
      Assert (Right_Of (Alef) <= Geometry_Of (Bet).X + 0.5 and then Right_Of (Bet) <= Geometry_Of ("x").X + 0.5,
              "isolates nest: an rtl span inside an ltr bdo puts its own letter after what it holds");

      Section ("bidi: unicode-bidi");
      Lay_Out ("<p class=""lat""><span style=""unicode-bidi: bidi-override; direction: rtl"">abc def</span></p>");
      Assert (Geometry_Of ("def").X < Geometry_Of ("abc").X and then Shaped_RTL ("abc"),
              "bidi-override rtl reverses Latin words and their letters");
      Lay_Out ("<p class=""lat""><span style=""unicode-bidi: embed; direction: rtl"">abc!</span></p>");
      Assert (Geometry_Of ("!").X < Geometry_Of ("abc").X,
              "embed rtl: a trailing neutral goes to the embedding's end, the left");
      Lay_Out ("<p class=""lat""><span style=""unicode-bidi: isolate-override; direction: rtl"">abc</span> x</p>");
      Assert (Shaped_RTL ("abc") and then Right_Of ("abc") <= Geometry_Of ("x").X + 0.5,
              "isolate-override: overridden inside, a neutral outside");
      Lay_Out ("<p style=""unicode-bidi: plaintext"">" & Alef & " <span class=""lat"">abc</span></p>");
      Assert (Right_Of ("abc") < Geometry_Of (Alef).X,
              "plaintext: the paragraph's direction from its first strong character");
      Lay_Out ("<p>" & Alef & " <span class=""lat"">abc</span></p>");
      Assert (Right_Of (Alef) <= Geometry_Of ("abc").X + 0.5, "without it the block's direction");

      Section ("bidi: wrapping a mixed paragraph");
      Lay_Out ("<p dir=""rtl"">" & Alef & " <span class=""lat"">one two three four five six seven"
               & " eight nine ten eleven twelve thirteen fourteen fifteen</span> " & Bet & "</p>");
      Assert (Geometry_Of ("fifteen").Y > Geometry_Of ("one").Y, "the paragraph takes two lines");
      Assert (Geometry_Of ("one").X < Geometry_Of ("two").X, "the first line's Latin in order");
      Assert (Near (Right_Of (Alef), Width) and then Right_Of ("one") < Geometry_Of (Alef).X,
              "after the Hebrew at its start");
      Assert (Geometry_Of ("fourteen").X < Geometry_Of ("fifteen").X
                and then Right_Of (Bet) < Geometry_Of ("fourteen").X,
              "the second line reordered on its own: the Hebrew at its end, the left");

      Section ("bidi: soft hyphens");
      Lay_Out ("<p dir=""rtl"">" & Alef & "</p>");
      declare
         Alone : constant Pixel_Type := Geometry_Of (Alef).Width;
         Shy   : constant String := U ([1 => 16#AD#]);

         --  First as drawn at the end of a line broken after it.
         function Broken (First : String) return String is
           (if Text_Item (First & Shy & "-") > 0 then First & Shy & "-"
            else First & Shy & Character'Val (16#E2#) & Character'Val (16#80#) & Character'Val (16#90#));

         --  First, a soft hyphen after it, and Bet in a block that holds
         --  one of them: broken between, First's right edge at Right.
         procedure Check (Dir, First, Class : String; RTL : Boolean; Right : Pixel_Type; What : String) is
         begin
            Lay_Out ("<p dir='" & Dir & "' style='width:" & Integer'Image (Integer (Alone + 12.0))
                     & "px'><span class='" & Class & "'>" & First & "&shy;</span>" & Bet & "</p>");
            Assert (Text_Item (Broken (First)) > 0
                      and then Geometry_Of (Bet).Y > Geometry_Of (Broken (First)).Y
                      and then Shaped_RTL (Broken (First)) = RTL
                      and then abs (Right_Of (Broken (First)) - Right) < 1.0,
                    What & Geometry_Of (Broken (First))'Image);
         end Check;
      begin
         Check ("rtl", Alef, "he", True, Pixel_Type'Rounding (Alone + 12.0),
                "a Hebrew word broken in rtl ends in its hyphen, at its left");
         Assert (Geometry_Of (Broken (Alef)).Width > Alone + 2.0, "which takes room");
         Check ("ltr", Alef, "he", True, Geometry_Of (Broken (Alef)).Width, "and in ltr");
         Check ("rtl", "abc", "lat", False, Pixel_Type'Rounding (Alone + 12.0), "a Latin one at its right");
      end;

      Section ("bidi: what does not need it");
      Lay_Out ("<p dir=""ltr"" class=""lat"">abc def</p><p>" & Alef & "</p>");
      Assert (T.Document_Item (W, Text_Item ("abc")).Shaping = Adi.Bidi.Shape_Default,
              "an ltr paragraph without anything right-to-left is laid out as it is");
   end Test_Bidi;

   procedure Test_Bidi_Boxes is
      Yellow : constant Color_Value := RGB (255, 255, 0);
   begin
      Section ("bidi: inline boxes");
      Lay_Out ("<p dir=""rtl"">" & Alef & " <a href=""#x"" style=""background-color: #ffff00;"
               & " padding: 0px 3px"">" & Bet & " <span class=""lat"">abc</span></a> " & Gimel & "</p>");
      Assert (Panel_With (Yellow, 2) = 0 or else Panel_Geometry (Yellow, 2).Width = 0.0,
              "a link whose runs stay together is one fragment");
      Assert (Panel_Geometry (Yellow).X <= Geometry_Of ("abc").X - 3.0 + 0.5
                and then Panel_Geometry (Yellow).X + Panel_Geometry (Yellow).Width
                         >= Right_Of (Bet) + 3.0 - 0.5,
              "over both directions, padded at both ends");
      Assert (Right_Of (Gimel) <= Panel_Geometry (Yellow).X + 0.5
                and then Panel_Geometry (Yellow).X + Panel_Geometry (Yellow).Width < Geometry_Of (Alef).X,
              "between the words around it");
      Assert (T.Document_Link_Count (W) >= 2, "its runs answer clicks");

      Lay_Out ("<p class=""lat""><span style=""background-color: #ffff00; padding: 0px 3px"">abc "
               & "<span class=""he"">" & Alef & "</span></span> <span class=""he"">" & Bet & "</span></p>");
      Assert (Panel_With (Yellow, 2) /= 0, "a box split by reordering draws two fragments");
      declare
         First  : constant Rectangle := Panel_Geometry (Yellow, 1);
         Second : constant Rectangle := Panel_Geometry (Yellow, 2);
         Left   : constant Rectangle := (if First.X < Second.X then First else Second);
         Right  : constant Rectangle := (if First.X < Second.X then Second else First);
      begin
         Assert (Left.X <= Geometry_Of ("abc").X - 3.0 + 0.5
                   and then Left.X + Left.Width <= Geometry_Of (Bet).X + 0.5,
                 "the left one holds abc and the start padding");
         Assert (Right.X >= Right_Of (Bet) - 0.5 and then Right.X <= Geometry_Of (Alef).X + 0.5
                   and then Right.X + Right.Width >= Right_Of (Alef) + 3.0 - 0.5,
                 "the right one the Hebrew and the end padding, the other Hebrew word between");
      end;
   end Test_Bidi_Boxes;

   --  Text items reading Needle, a leading space aside; or starting with it.
   function Count_Text (Needle : String) return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         if T.Document_Item (W, I).Kind = Adi.Widget.Text_Item
           and then Trim (To_String (T.Document_Item (W, I).Text_Content)) = Needle
         then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Count_Text;

   function Count_Starting (Needle : String) return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         declare
            Text : constant String := Trim (To_String (T.Document_Item (W, I).Text_Content));
         begin
            if T.Document_Item (W, I).Kind = Adi.Widget.Text_Item
              and then Text'Length >= Needle'Length
              and then Text (Text'First .. Text'First + Needle'Length - 1) = Needle
            then
               N := N + 1;
            end if;
         end;
      end loop;
      return N;
   end Count_Starting;

   --  The leftmost text item's X on the row at Y, From or right of it.
   function Row_Left (Y : Pixel_Type; From : Pixel_Type := 0.0) return Pixel_Type is
      Left : Pixel_Type := Pixel_Type'Last;
   begin
      for I in 1 .. T.Document_Item_Count (W) loop
         declare
            It : constant Adi.Widget.Item := T.Document_Item (W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item and then Near (It.Geometry.Y, Y)
              and then It.Geometry.X >= From
              and then Trim (To_String (It.Text_Content)) /= ""
            then
               Left := Pixel_Type'Min (Left, It.Geometry.X);
            end if;
         end;
      end loop;
      return Left;
   end Row_Left;

   --  Deep nesting and many controls: bounded. No count sees bidi
   --  resolution, so the clock keeps a hang guard (Hang_Guard).
   procedure Test_Bidi_Hostile is
      use type Ada.Calendar.Time;
      Deep  : Unbounded_String;
      Start : Ada.Calendar.Time;
      RLE_U : constant String := [Character'Val (16#E2#), Character'Val (16#80#), Character'Val (16#AB#)];
      PDF_U : constant String := [Character'Val (16#E2#), Character'Val (16#80#), Character'Val (16#AC#)];
   begin
      Section ("bidi: hostile input");
      Append (Deep, "<p dir=""rtl"">");
      for I in 1 .. 300 loop
         Append (Deep, (if I mod 2 = 0 then "<span dir=""rtl"">x" else "<bdo dir=""ltr"">" & Alef));
      end loop;
      Append (Deep, "<p>" & Bet);
      for I in 1 .. 20_000 loop
         Append (Deep, RLE_U & "a(");
      end loop;
      for I in 1 .. 20_000 loop
         Append (Deep, PDF_U & ")");
      end loop;
      Start := Ada.Calendar.Clock;
      Lay_Out (To_String (Deep));
      Assert (Ada.Calendar.Clock - Start < Hang_Guard,
              "nested isolates and 40,000 controls lay out within the hang guard");
      Assert (Count_Text ("x") = 150 and then Count_Text (Alef) = 150,
              "every nested element's text is laid out");
      Assert (Count_Starting (Bet) = 1 and then T.Document_Item_Count (W) < 2_000,
              "the run of controls is laid out in a bounded number of pieces");

      Section ("bidi: limits");
      --  One word alternating directions: Max_Bidi_Run_Pieces pieces.
      Deep := Null_Unbounded_String;
      Append (Deep, "<p dir=""rtl"">");
      for I in 1 .. 50_000 loop
         Append (Deep, "a" & U ([16#5D0#]));
      end loop;
      Append (Deep, "</p>");
      Start := Ada.Calendar.Clock;
      Lay_Out (To_String (Deep));
      Assert (Ada.Calendar.Clock - Start < Hang_Guard,
              "a word of 100,000 level changes lays out within the hang guard");
      Assert (T.Document_Item_Count (W) <= T.Max_Bidi_Run_Pieces + 10,
              "in at most Max_Bidi_Run_Pieces pieces");

      --  250 nested drawn boxes around words alternating directions: one
      --  fragment each, but items kept at every level change.
      Deep := Null_Unbounded_String;
      Append (Deep, "<p dir=""rtl"" style=""white-space: nowrap"">");
      for I in 1 .. 250 loop
         Append (Deep, "<span style=""background-color: #ff0000"">");
      end loop;
      for I in 1 .. 2_000 loop
         Append (Deep, "a " & Alef & " ");
      end loop;
      Append (Deep, "</p>");
      Start := Ada.Calendar.Clock;
      Lay_Out (To_String (Deep));
      Assert (Ada.Calendar.Clock - Start < Hang_Guard,
              "250 boxes over 4,000 level changes lay out within the hang guard");
      Assert (T.Document_Item_Count (W) <= 6_000 + 250 + HV.Max_Bidi_Line_Slots + 20,
              "the line keeps at most Max_Bidi_Line_Slots items past each box's first");
      Assert (HV.Statistics (W).Bidi_Undrawn = 0, "and draws every fragment");

      --  20 times 250 nested boxes each split in two by reordering: past
      --  Max_Bidi_Line_Slots the second fragments are not drawn.
      Deep := Null_Unbounded_String;
      Append (Deep, "<p style=""white-space: nowrap"">");
      for K in 1 .. 20 loop
         for I in 1 .. 250 loop
            Append (Deep, "<span style=""background-color: #ff0000"">");
         end loop;
         Append (Deep, Bet & "1");
         for I in 1 .. 250 loop
            Append (Deep, "</span>");
         end loop;
         Append (Deep, "2 ");
      end loop;
      Append (Deep, "</p>");
      Lay_Out (To_String (Deep));
      Assert (T.Document_Item_Count (W) <= 20 * 250 + HV.Max_Bidi_Line_Slots + 200,
              "split boxes keep at most Max_Bidi_Line_Slots items more");
      Assert (HV.Statistics (W).Bidi_Undrawn > 0, "the fragments past it are not drawn, and counted");

      --  250 nested embeddings broken 20,000 times: past
      --  Max_Bidi_Block_Characters the block is laid out unreordered.
      Deep := Null_Unbounded_String;
      Append (Deep, "<p>");
      for I in 1 .. 250 loop
         Append (Deep, "<span style=""unicode-bidi: embed; direction: rtl"">");
      end loop;
      for I in 1 .. 20_000 loop
         Append (Deep, "a<br>");
      end loop;
      Append (Deep, Alef & "</p>");
      Start := Ada.Calendar.Clock;
      Lay_Out (To_String (Deep));
      Assert (Ada.Calendar.Clock - Start < Hang_Guard,
              "250 embeddings over 20,000 breaks lay out within the hang guard");
      Assert (HV.Statistics (W).Bidi_Unordered = 1 and then HV.Statistics (W).Bidi_Blocks = 0,
              "the block passes Max_Bidi_Block_Characters and is laid out unreordered");
      Assert (Count_Text ("a") = 20_000, "all of it");

      --  Fewer breaks fit: Max_Bidi_Reopened controls a break.
      Deep := Null_Unbounded_String;
      Append (Deep, "<p>");
      for I in 1 .. 250 loop
         Append (Deep, "<span style=""unicode-bidi: embed; direction: rtl"">");
      end loop;
      for I in 1 .. 2_000 loop
         Append (Deep, "a<br>");
      end loop;
      Append (Deep, "</p>");
      Lay_Out (To_String (Deep));
      Assert (HV.Statistics (W).Bidi_Unordered = 0 and then HV.Statistics (W).Bidi_Blocks = 1,
              "a break opens at most Max_Bidi_Reopened controls again");

      Deep := Null_Unbounded_String;
      Append (Deep, "<p>" & Alef & " ");
      for I in 1 .. HV.Max_Bidi_Block_Characters / 8 + 1 loop
         Append (Deep, "abcdefg ");
      end loop;
      Append (Deep, "</p><p>" & Bet & " xyz</p>");
      Lay_Out (To_String (Deep));
      Assert (HV.Statistics (W).Bidi_Unordered = 1 and then HV.Statistics (W).Bidi_Blocks = 1,
              "a block past the cap is unreordered, the next one reordered");
      Assert (Shaped_RTL (Bet) and then not Shaped_RTL ("xyz"), "the next one's runs by their levels");
   end Test_Bidi_Hostile;

   procedure Test_Bidi_Review is
      Yellow : constant Color_Value := RGB (255, 255, 0);
      PS     : constant String :=
        [Character'Val (16#E2#), Character'Val (16#80#), Character'Val (16#A9#)];
      Words  : Unbounded_String;
      Plain  : array (1 .. 6) of Pixel_Type;
   begin
      Section ("bidi: markers and spacers");
      Lay_Out ("<ul dir=""rtl"" style=""list-style-position: inside""><li>" & Alef & "</li></ul>");
      Assert (Image_X (1) >= Right_Of (Alef) + 3.0,
              "an inside marker keeps its gap on a reordered line");
      Lay_Out ("<p dir=""rtl"">" & Alef & "<span style=""margin: 0px 20px""></span>" & Bet & "</p>");
      Assert (Geometry_Of (Alef).X - Right_Of (Bet) >= 39.5,
              "an empty inline element's margins keep their room");

      Section ("bidi: paragraph separators in text");
      Lay_Out ("<p style=""unicode-bidi: plaintext"">abc " & PS & Alef & " <img alt=""xyz""></p>");
      Assert (Right_Of ("xyz") <= Geometry_Of (Alef).X + 0.5,
              "a paragraph after a separator in the same text takes its own direction");

      Section ("bidi: edges of a box reordering splits (CSS Writing Modes 3, 2.4.5)");
      --  Logically its Hebrew comes first; visually its digit is leftmost.
      Lay_Out ("<p><span style=""background-color: #ffff00; padding: 0px 2px 0px 10px"">"
               & Bet & "1</span>2</p>");
      declare
         First  : constant Rectangle := Panel_Geometry (Yellow, 1);
         Second : constant Rectangle := Panel_Geometry (Yellow, 2);
         Left   : constant Rectangle := (if First.X < Second.X then First else Second);
         Right  : constant Rectangle := (if First.X < Second.X then Second else First);
      begin
         Assert (Geometry_Of ("1").X < Geometry_Of ("2").X
                   and then Geometry_Of ("2").X < Geometry_Of (Bet).X,
                 "the box is split by the digit outside it");
         Assert (Near (Left.X, Geometry_Of ("1").X - 10.0),
                 "the left edges on the leftmost fragment, though not the logically first");
         Assert (Near (Right.X + Right.Width, Right_Of (Bet) + 2.0)
                   and then Near (Right.X, Geometry_Of (Bet).X),
                 "the right edges on the rightmost, nothing at the split");
      end;
      --  An rtl box in an ltr parent: its edges by the parent's direction.
      Lay_Out ("<p class=""he"">" & Gimel & " <span dir=""rtl"" style=""background-color: #ffff00;"
               & " padding: 0px 2px 0px 10px"">" & Alef & " " & Bet & " " & Gimel & " " & Alef & " "
               & Bet & " " & Gimel & " " & Alef & " " & Bet & " " & Gimel & " " & Alef & " " & Bet
               & " " & Gimel & " " & Alef & " " & Bet & " " & Gimel & "</span></p>");
      declare
         First : constant Rectangle := Panel_Geometry (Yellow, 1);
      begin
         Assert (Panel_With (Yellow, 2) /= 0
                   and then Panel_Geometry (Yellow, 2).Y > First.Y,
                 "the box takes two lines");
         Assert (Near (First.X, Row_Left (First.Y, First.X) - 10.0),
                 "first line: the left padding, the parent being ltr");
      end;

      Section ("bidi: what stays as it was");
      Lay_Out ("<p class=""lat"">one two three four five six</p>");
      for K in 1 .. 6 loop
         Plain (K) := Geometry_Of
           ((case K is when 1 => "one", when 2 => "two", when 3 => "three",
                       when 4 => "four", when 5 => "five", when others => "six")).X;
      end loop;
      Lay_Out ("<p class=""lat"">one two three four five six <span class=""he"">" & Alef & "</span></p>");
      Assert (HV.Statistics (W).Bidi_Blocks = 1, "a block with a Hebrew word is reordered");
      Assert ((for all K in 1 .. 6 =>
                 Near (Plain (K), Geometry_Of
                   ((case K is when 1 => "one", when 2 => "two", when 3 => "three",
                               when 4 => "four", when 5 => "five", when others => "six")).X)),
              "its Latin words where an unreordered block puts them");
      Lay_Out ("<p class=""lat"">one two three four five six</p><p>" & Alef & "</p>");
      Assert (HV.Statistics (W).Bidi_Blocks = 1
                and then T.Document_Item (W, Text_Item ("one")).Shaping = Adi.Bidi.Shape_Default
                and then Near (Plain (6), Geometry_Of ("six").X),
              "an ltr block beside it is laid out as without one");

      Section ("bidi: met during the layout");
      Lay_Out ("<style>p.r { direction: rtl; }</style><p class=""r lat"">abc def!</p>");
      Assert (Text_Item ("!") > 0 and then Right_Of ("!") <= Geometry_Of ("abc").X + 0.5,
              "a style giving direction: rtl lays out again, reordered");
      Lay_Out ("<style>p.g::after { content: ' " & Alef & " " & Bet & "'; }</style>"
               & "<p class=""g lat"">abc</p>");
      Assert (Right_Of (Bet) <= Geometry_Of (Alef).X + 0.5 and then Right_Of ("abc") < Geometry_Of (Bet).X,
              "generated right-to-left text lays out again, reordered");

      Section ("bidi: bytes and white space");
      Lay_Out ("<p dir=""rtl"">" & U ([16#E9#]) & "t" & [Character'Val (16#FF#), Character'Val (16#C3#)]
               & "x " & Alef & " " & U ([16#3B1#, 16#3B2#]) & "</p>");
      Assert (Near (Right_Of (Alef), Width - 0.0) or else Right_Of (Alef) > Geometry_Of (U ([16#3B1#, 16#3B2#])).X,
              "multi-byte and invalid UTF-8 in a reordered block");
      Lay_Out ("<pre dir=""rtl"" class=""he"">" & Alef & " abc" & ASCII.LF & Bet & " def</pre>");
      Assert (Right_Of ("abc") <= Geometry_Of (Alef).X + 0.5 and then Right_Of ("def") <= Geometry_Of (Bet).X + 0.5
                and then Geometry_Of (Bet).Y > Geometry_Of (Alef).Y,
              "pre: each line a paragraph of its own");
      Lay_Out ("<p dir=""rtl"" class=""he"" style=""white-space: pre-wrap"">" & Alef & "  abc" & ASCII.LF
               & Bet & " def</p>");
      Assert (Right_Of ("abc") <= Geometry_Of (Alef).X + 0.5 and then Geometry_Of (Bet).Y > Geometry_Of (Alef).Y,
              "pre-wrap");
      Lay_Out ("<p dir=""rtl"" class=""he"" style=""white-space: pre-line"">" & Alef & "   abc" & ASCII.LF
               & Bet & " def</p>");
      Assert (Right_Of ("abc") <= Geometry_Of (Alef).X + 0.5 and then Right_Of ("def") <= Geometry_Of (Bet).X + 0.5
                and then Geometry_Of (Bet).Y > Geometry_Of (Alef).Y,
              "pre-line");

      Section ("bidi: an image is U+FFFC");
      Lay_Out ("<p dir=""rtl"">" & Alef & " <img style=""width: 20px; height: 10px""> <span class=""lat"">abc</span></p>");
      Assert (Right_Of ("abc") <= Image_X (1) + 0.5 and then Image_X (1) + 20.0 <= Geometry_Of (Alef).X + 0.5,
              "a neutral between the Hebrew and the Latin, at the paragraph's level");

      Section ("bidi: random boxes keep enough items");
      declare
         Seed : Long_Long_Integer := 12345;
         function Next return Natural is
         begin
            Seed := (Seed * 1_103_515_245 + 12_345) mod 2 ** 31;
            return Natural (Seed / 65_536);
         end Next;
         Undrawn : Natural := 0;
      begin
         for Doc in 1 .. 300 loop
            Words := Null_Unbounded_String;
            Append (Words, (case Next mod 4 is
                               when 0 => "<p dir=""rtl"">",
                               when 1 => "<p>",
                               when 2 => "<p dir=""rtl"" style=""white-space: pre-wrap"">",
                               when others => "<p style=""white-space: pre-wrap"">"));
            declare
               Open : Natural := 0;
            begin
               for K in 1 .. 40 loop
                  case Next mod 8 is
                     when 0 =>
                        if Open < 6 then
                           Append (Words, "<span style=""background-color: #00ff00; padding: 0px 2px"">");
                           Open := Open + 1;
                        end if;
                     when 7 =>
                        if Open < 6 then
                           Append (Words, (if Next mod 2 = 0
                                           then "<span dir=""rtl"" style=""border: 1px solid red"">"
                                           else "<span dir=""ltr"" style=""background-color: #0000ff"">"));
                           Open := Open + 1;
                        end if;
                     when 1 =>
                        if Open > 0 then
                           Append (Words, "</span>");
                           Open := Open - 1;
                        end if;
                     when 2 => Append (Words, Alef & " ");
                     when 3 => Append (Words, "abc ");
                     when 4 => Append (Words, "12 ");
                     when 5 => Append (Words, Bet & "x" & Gimel);
                     when others => Append (Words, "(" & Alef & ") ");
                  end case;
               end loop;
            end;
            Append (Words, "</p>");
            Lay_Out (To_String (Words));
            Undrawn := Undrawn + HV.Statistics (W).Bidi_Undrawn;
         end loop;
         Assert (Undrawn = 0, "no fragment of 300 random documents is left without an item");
      end;
   end Test_Bidi_Review;

   Regular : Adi.CSS_Styles.Font_Handle;
begin
   Start_Suite ("html_view_rtl_test");
   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Regular := Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf");
   Adi.Font.Set_Default_Font (Regular);
   Assert (Adi.Font.Load ("vendor/noto-rtl/NotoSansHebrew-Regular.ttf") /= Null_Font,
           "Noto Sans Hebrew loads");
   W := HV.Create_Handle;

   Test_Attribute;
   Test_Selector;
   Test_Lines;
   Test_Blocks;
   Test_Static_Position;
   Test_Inline_Boxes;
   Test_More_Rtl;
   Test_Bidi;
   Test_Bidi_Boxes;
   Test_Bidi_Hostile;
   Test_Bidi_Review;

   Finish;
end Html_View_Rtl_Test;
