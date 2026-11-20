pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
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
     (if S'Length > 0 and then S (S'First) = ' ' then S (S'First + 1 .. S'Last) else S);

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

      Section ("html's and body's dir reach the root");
      Lay_Out ("<html dir=""rtl""><body><p id=""a"">x</p></body></html>");
      Assert (Is_RTL (""), "html dir=rtl: the root is rtl");
      Lay_Out ("<html><body dir=""rtl""><p id=""a"">x</p></body></html>");
      Assert (Is_RTL (""), "body dir=rtl: the root is rtl");
      Lay_Out ("<html dir=""ltr""><body dir=""rtl""><p id=""a"">x</p></body></html>");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("")), "html's dir wins over body's");
      Lay_Out ("<p id=""a"">x</p>");
      Assert (not Opt_Direction.Is_Set (Direction_Of ("")), "without either, no hint");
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
      Assert (Item_Style (Alef).Direction = Dir_RTL, "the runs are rtl");
      Line_W := Right_Of (Alef) - Geometry_Of (Gimel).X;
      Assert (Line_W > 0.0 and then Line_W < Width, "the line is narrower than the block");

      Lay_Out ("<p>" & Alef & " " & Bet & "</p>");
      Assert (Near (Geometry_Of (Alef).X, 0.0) and then Geometry_Of (Bet).X > Geometry_Of (Alef).X,
              "ltr is unchanged: the first word at the left");
      Assert (T.Document_Item (W, Text_Item (Bet)).Text_Offset_X > 0.0,
              "a Hebrew word in an ltr line draws its leading space at its left");

      Lay_Out ("<div dir=""rtl""><p>" & Alef & " <span class=""lat"">abc</span></p></div>");
      Assert (Geometry_Of ("abc").X < Geometry_Of (Alef).X, "a Latin word left of the Hebrew");
      Assert (T.Document_Item (W, Text_Item ("abc")).Text_Offset_X < 0.0,
              "a Latin word in an rtl line draws its leading space at its right");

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
      Assert (Item_Style (Alef).Unicode_Bidi = Bidi_Isolate_Override
                and then Item_Style (Alef).Direction = Dir_LTR,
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
      Assert (Near (Image_X (1), Width - 10.0), "rtl: the image at the right edge");
      Assert (Near (Image_X (2), 0.0),
              "ltr: at the left edge; an inline image's margins take no room either way");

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

      Section ("an element's dir inside a line of the other direction");
      Lay_Out ("<p><span dir=""rtl"">" & Alef & " " & Bet & "</span></p>");
      Assert (Geometry_Of (Alef).X < Geometry_Of (Bet).X,
              "the words keep the ltr block's order until bidi reordering");
      Assert (Item_Style (Alef).Direction = Dir_RTL, "though each is rtl");
   end Test_More_Rtl;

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
   Test_Inline_Boxes;
   Test_More_Rtl;

   Finish;
end Html_View_Rtl_Test;
