pragma Ada_2022;

with Ada.Calendar;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with Adi.Core;
use type Adi.Core.Pixel_Type;
with Adi.CSS_Styles;
with Adi.Font;
with Adi.Image;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.SVG;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Interfaces;
with Test_Support;          use Test_Support;

--  Inline SVG drawn from its nodes with the document's CSS: presentation
--  attributes, rules, the style attribute and inheritance, checked on the
--  pixels plutosvg draws from the text the view draws the svg from.
procedure Html_View_Svg_Paint_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.SVG.Document_Access;
   use type Adi.SVG.Pixel_Buffer_Access;
   use type Adi.Image.Image_Handle;
   use type Adi.Widget.Item_Kind;
   use type Interfaces.Unsigned_32;

   procedure Free is new Ada.Unchecked_Deallocation (Adi.SVG.Pixel_Buffer, Adi.SVG.Pixel_Buffer_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Adi.SVG.Document'Class, Adi.SVG.Document_Access);

   W : HV.Html_View_Handle;

   function Has (Text, Part : String) return Boolean is
     (Ada.Strings.Fixed.Index (Text, Part) > 0);

   function Count (Text, Part : String) return Natural is
     (Ada.Strings.Fixed.Count (Text, Part));

   --  Every test svg is 10 by 10, drawn at that size.
   Side : constant := 10;

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 400.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   function Source (K : Positive := 1) return String is (T.Drawn_SVG_Source (W, K));

   --  The image item drawing the K-th svg, or none.
   function Item_Image (K : Positive := 1) return Adi.Image.Image_Handle is
      Seen : Natural := 0;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Image_Item then
               Seen := Seen + 1;
               if Seen = K then
                  return It.Image_Source;
               end if;
            end if;
         end;
      end loop;
      return Adi.Image.Null_Image_Handle;
   end Item_Image;

   --  The pixel at X, Y of the K-th svg as the view draws it, ARGB:
   --  its text drawn by plutosvg in its currentColor.
   function Pixel (X, Y : Natural; K : Positive := 1) return Interfaces.Unsigned_32 is
      Doc    : Adi.SVG.Document_Access := Adi.SVG.Load_From_String (Source (K));
      Px     : Adi.SVG.Pixel_Buffer_Access;
      Result : Interfaces.Unsigned_32 := 16#DEAD_BEEF#;
   begin
      if Doc = null then
         return Result;
      end if;
      Px := Adi.SVG.Render_ARGB32 (Doc.all, Side, Side, T.Drawn_SVG_Color (W, K));
      if Px /= null then
         Result := Interfaces.Unsigned_32 (Px (Y * Side + X));
         Free (Px);
      end if;
      Adi.SVG.Destroy (Doc.all);
      Free (Doc);
      return Result;
   end Pixel;

   function Hex (V : Interfaces.Unsigned_32) return String is
      D : constant String := "0123456789ABCDEF";
      R : String (1 .. 8);
      X : Interfaces.Unsigned_32 := V;
   begin
      for K in reverse R'Range loop
         R (K) := D (Natural (X mod 16) + 1);
         X := X / 16;
      end loop;
      return R;
   end Hex;

   --  The view draws the K-th svg as the image of its drawn text.
   procedure Expect_Drawn (What : String; K : Positive := 1) is
   begin
      Assert (Item_Image (K) /= Adi.Image.Null_Image_Handle
              and then Item_Image (K) = T.Drawn_SVG_Image (W, K),
              What & ": the item draws the image of the text drawn");
   end Expect_Drawn;

   procedure Expect_Pixel
     (X, Y : Natural; Want : Interfaces.Unsigned_32; What : String; K : Positive := 1)
   is
      Got : constant Interfaces.Unsigned_32 := Pixel (X, Y, K);
   begin
      Assert (Got = Want, What & ": got " & Hex (Got) & ", want " & Hex (Want) & " in " & Source (K => K));
   end Expect_Pixel;

   --  The pixel's alpha is about A.
   procedure Expect_Alpha (X, Y : Natural; A : Natural; What : String) is
      Got : constant Natural := Natural (Pixel (X, Y) / 16#100_0000#);
   begin
      Assert (abs (Got - A) <= 2, What & ": alpha" & Got'Image & ", want" & A'Image & " in " & Source);
   end Expect_Alpha;

   White : constant := 16#FFFF_FFFF#;
   Black : constant := 16#FF00_0000#;
   Red   : constant := 16#FFFF_0000#;
   Green : constant := 16#FF00_FF00#;
   Blue  : constant := 16#FF00_00FF#;
   Clear : constant := 16#0000_0000#;

   Left  : constant String := "d='M0 0H5V10H0Z'";
   Right : constant String := "d='M5 0H10V10H5Z'";

   --  A square over the left half and one over the right, each 5 wide.
   function Halves (L, R : String) return String is
     ("<path " & L & " " & Left & "/><path " & R & " " & Right & "/>");

   function SVG (Inner : String; Attrs : String := "") return String is
     ("<svg width='10' height='10' viewBox='0 0 10 10'" & Attrs & ">" & Inner & "</svg>");

   procedure Test_Paint is
   begin
      Section ("CSS on svg content");

      Lay_Out ("<style>body { background: black } svg { fill: currentColor; color: white }</style>"
               & SVG (Halves ("", "fill='black'")));
      Assert (T.Drawn_From_Nodes (W, 1), "an svg is drawn from its nodes");
      Expect_Drawn ("currentColor");
      Expect_Pixel (2, 5, White, "svg { fill: currentColor; color: white } paints white");
      Expect_Pixel (7, 5, Black, "a path's fill attribute stands over what it inherits");

      Lay_Out ("<style>.icon path { fill: #ff0000 }</style>"
               & SVG (Halves ("fill='blue'", "class='k'"), " class='icon'"));
      Expect_Pixel (2, 5, Red, "a class rule on path beats its fill attribute");
      Expect_Pixel (7, 5, Red, "and paints one without");

      Lay_Out ("<style>g.grp { fill: #00ff00 }</style>"
               & SVG ("<g class='grp'>" & Halves ("", "") & "</g><path d='M0 9H10V10H0Z'/>"));
      Expect_Pixel (2, 5, Green, "fill inherited from g");
      Expect_Pixel (2, 9, Black, "not outside it");

      Lay_Out ("<style>.x { fill: #00ff00 }</style><div class='x'><span>"
               & SVG (Halves ("", "fill='blue'")) & "</span></div>");
      Expect_Pixel (2, 5, Green, "fill inherited from an HTML ancestor");
      Expect_Pixel (7, 5, Blue, "under a path's attribute");

      Lay_Out ("<div style='fill: #00ff00'>" & SVG (Halves ("", ""), " fill='red'") & "</div>");
      Expect_Pixel (2, 5, Red, "the svg's own attribute over what it inherits");

      Lay_Out ("<style>.r { fill: #ff0000 }</style>"
               & SVG (Halves ("fill='blue' class='r'", "fill='blue' class='r' style='fill: #00ff00'")));
      Expect_Pixel (2, 5, Red, "a rule beats a presentation attribute");
      Expect_Pixel (7, 5, Green, "the style attribute beats a rule");

      Lay_Out ("<style>path.a { fill: #ff0000 !important } path.b { fill: #ff0000 !important }</style>"
               & SVG (Halves ("class='a' style='fill: blue'", "class='b' style='fill: #00ff00 !important'")));
      Expect_Pixel (2, 5, Red, "!important beats the style attribute");
      Expect_Pixel (7, 5, Green, "the style attribute's !important beats a rule's");

      Lay_Out ("<style>#s path { fill: #ff0000 } path { fill: #00ff00 } path.c { fill: #0000ff }"
               & " path { fill: #00ff00 }</style>"
               & SVG (Halves ("", "class='c'"), " id='s'"));
      Expect_Pixel (2, 5, Red, "specificity: an id selector across the svg");
      Expect_Pixel (7, 5, Red, "over a class");
      Lay_Out ("<style>path.c { fill: #0000ff } path { fill: #00ff00 }</style>"
               & SVG (Halves ("", "class='c'")));
      Expect_Pixel (2, 5, Green, "a type rule");
      Expect_Pixel (7, 5, Blue, "a class rule over it, written first");

      Lay_Out ("<style>:root { --c: #ff0000 } .b { --c: #0000ff } path { fill: var(--c) }</style>"
               & SVG (Halves ("", "class='b'")));
      Expect_Pixel (2, 5, Red, "var() in fill");
      Expect_Pixel (7, 5, Blue, "each element's own custom properties");

      Lay_Out ("<style>g { --c: #00ff00 }</style>"
               & SVG ("<g>" & Halves ("style='fill: var(--c)'", "fill='var(--c)'") & "</g>"));
      Expect_Pixel (2, 5, Green, "var() in the style attribute, from the g");
      Expect_Pixel (7, 5, Black, "a presentation attribute naming var() is invalid");

      Lay_Out ("<style>path { fill: none }</style>" & SVG (Halves ("fill='red'", "")));
      Expect_Pixel (2, 5, Clear, "fill: none");

      Lay_Out (SVG ("<g fill='red'>" & Halves ("fill='inherit'", "fill='blue !important'") & "</g>"));
      Expect_Pixel (2, 5, Red, "fill='inherit' inherits");
      Expect_Pixel (7, 5, Red, "a presentation attribute with !important is invalid");

      Lay_Out ("<style>path { fill: #ff0000 } path:first-child { fill: #00ff00 }"
               & " path + path { fill: #0000ff }</style>" & SVG (Halves ("", "")));
      Expect_Pixel (2, 5, Green, ":first-child among the svg's elements");
      Expect_Pixel (7, 5, Blue, "a sibling combinator");

      Lay_Out ("<style>[data-k=on] { fill: #ff0000 } path#b { fill: #0000ff }</style>"
               & SVG (Halves ("data-k='on'", "id='b'")));
      Expect_Pixel (2, 5, Red, "an attribute selector");
      Expect_Pixel (7, 5, Blue, "an id inside the svg");

      HV.Set_Default_Stylesheet_String (W, "path { fill: #ff0000 } g { fill: #00ff00 }");
      Lay_Out (SVG ("<g>" & Halves ("", "") & "</g>"));
      Expect_Pixel (2, 5, Black, "the default sheet's rules do not reach svg content");
      HV.Set_Default_Stylesheet_String (W, "");

      Lay_Out ("<style>p { color: red }</style>" & SVG (Halves ("", ""), " color='#00ff00' fill='currentColor'"));
      Expect_Pixel (2, 5, Green, "the svg's color attribute stands without a rule");

      Lay_Out ("<style>svg { color: #0000ff }</style>"
               & SVG (Halves ("", ""), " color='#00ff00' fill='currentColor'"));
      Expect_Pixel (2, 5, Blue, "a rule's color beats it");

      Lay_Out ("<style>svg { fill: currentColor; color: #ff0000 } .c { color: #00ff00 }</style>"
               & SVG (Halves ("class='c'", "")));
      Expect_Pixel (2, 5, Green, "currentColor is each element's own color");
      Expect_Pixel (7, 5, Red, "and the svg's where it has none");

      Lay_Out ("<style>p { color: #0000ff }</style><p>"
               & SVG (Halves ("fill='currentColor'", "")) & "</p>");
      Expect_Pixel (2, 5, Blue, "an inherited color is what currentColor paints");
   end Test_Paint;

   procedure Test_Stroke is
   begin
      Section ("stroke, opacity, display, visibility");

      Lay_Out ("<style>path.l { stroke: #0000ff; stroke-width: 4; fill: none }</style>"
               & SVG ("<path class='l' d='M0 5H10'/>"));
      Expect_Pixel (5, 5, Blue, "stroke and stroke-width");
      Expect_Pixel (5, 1, Clear, "the stroke is 4 wide");
      Expect_Pixel (5, 8, Clear, "fill: none");

      Lay_Out ("<style>path { stroke: #0000ff; stroke-width: 4; stroke-dasharray: 2; fill: none }</style>"
               & SVG ("<path d='M0 5H10'/>"));
      Expect_Pixel (1, 5, Blue, "a dash");
      Expect_Pixel (3, 5, Clear, "a gap");
      Expect_Pixel (5, 5, Blue, "the next dash");

      Lay_Out ("<style>path { stroke: #0000ff; stroke-width: 4; stroke-dasharray: 2;"
               & " stroke-dashoffset: 2; fill: none }</style>" & SVG ("<path d='M0 5H10'/>"));
      Expect_Pixel (1, 5, Clear, "stroke-dashoffset moves the dashes");

      Lay_Out ("<style>path { stroke: #0000ff; stroke-width: 0.25em; fill: none }</style>"
               & SVG ("<path d='M0 5H10'/>", " style='font-size: 16px'"));
      Assert (Has (Source, "stroke-width=""4"""), "em in user units: " & Source);
      Expect_Pixel (5, 3, Blue, "a stroke 4 wide");

      Lay_Out ("<style>path { stroke: #0000ff; stroke-width: 50%; fill: none }</style>"
               & SVG ("<path d='M0 5H10'/>"));
      Assert (Has (Source, "stroke-width=""50%"""), "a percentage stays one, of the viewport's diagonal");
      Expect_Pixel (5, 3, Blue, "a stroke 5 wide");

      Lay_Out ("<style>path { fill: #ff0000; fill-opacity: 0.5 }</style>" & SVG (Halves ("", "")));
      Expect_Alpha (2, 5, 128, "fill-opacity");

      Lay_Out ("<style>g { opacity: 0 } path { stroke: red; stroke-opacity: 0; stroke-width: 4 }</style>"
               & SVG ("<g>" & Halves ("", "") & "</g><path d='M0 9H10' fill='none'/>"));
      Expect_Pixel (2, 5, Clear, "opacity on a g");
      Expect_Pixel (2, 9, Clear, "stroke-opacity");

      Lay_Out ("<style>path { fill: #ff0000 } .h { display: none } .v { visibility: hidden }</style>"
               & SVG (Halves ("class='h'", "class='v'")));
      Expect_Pixel (2, 5, Clear, "display: none");
      Expect_Pixel (7, 5, Clear, "visibility: hidden");
      Assert (not Has (Source, "<path d=""M0 0H5V10H0Z""")
              and then not Has (Source, "display"),
              "an element display: none is left out where nothing can reach into it: " & Source);

      Lay_Out (SVG ("<g visibility='hidden'>" & Halves ("", "visibility='visible'") & "</g>"));
      Expect_Pixel (2, 5, Clear, "visibility inherits");
      Expect_Pixel (7, 5, Black, "and visible inside hidden is drawn");

      Lay_Out (SVG ("<g style='display: none'><path id='p' " & Left & " fill='red'/></g>"
                    & "<use href='#p'/>" & "<rect x='5' width='5' height='10' display='none'/>"));
      Expect_Pixel (2, 5, Red, "an instance of an element inside display: none is drawn");
      Expect_Pixel (7, 5, Clear, "a display attribute");

      Lay_Out (SVG ("<g style='display: contents'>" & Halves ("", "style='display: contents'") & "</g>"));
      Expect_Pixel (2, 5, Black, "display: contents on a g draws its content");
      Expect_Pixel (7, 5, Clear, "on a path it is display: none");

      Lay_Out ("<style>path { fill: context-fill } use path { stroke: context-stroke }</style>"
               & SVG (Halves ("", "")));
      Expect_Pixel (2, 5, Clear, "context-fill without a context element is none");
   end Test_Stroke;

   procedure Test_Sheets_And_State is
      First_Image : Adi.Image.Image_Handle;
      Derived     : Natural;
   begin
      Section ("style elements in svg, :hover, use");

      Lay_Out (SVG ("<style>.q { fill: #00ff00 }</style>" & Halves ("class='q'", "")));
      Expect_Pixel (2, 5, Green, "a style element inside the svg is a document sheet");
      Expect_Pixel (7, 5, Black, "its rules select");

      Lay_Out (SVG ("<style type='text/plain'>.q { fill: #00ff00 }</style>"
                    & "<style media='print'>path { fill: #ff0000 }</style>"
                    & "<style type='TEXT/CSS' media='all'>.r { fill: #0000ff }</style>"
                    & Halves ("class='q'", "class='r'")));
      Expect_Pixel (2, 5, Black, "a style element of another type is no sheet");
      Expect_Pixel (7, 5, Blue, "text/css in any case, and its media");

      Lay_Out ("<style>path { fill: #ff0000 }</style>" & SVG ("<style>path { fill: #00ff00 }</style>"
               & Halves ("", "")) & "<style>path { fill: #0000ff }</style>"
               & SVG ("<style>path { stroke: none }</style>" & Halves ("", "")));
      Expect_Pixel (2, 5, Blue, "sheets in document order: the last one wins");

      Lay_Out ("<style>p { color: #000 } a:hover path { fill: #ff0000 }</style>"
               & "<p><a href='#x'>go" & SVG (Halves ("", "")) & "</a></p>");
      Expect_Pixel (2, 5, Black, "not hovered");
      First_Image := Item_Image;
      Adi.Widget.Set_Hovered (+W);
      declare
         G : constant Adi.Core.Rectangle := T.Document_Link_Geometry (W, 1);
      begin
         Adi.Widget.On_Mouse_Move (+W, X => G.X + 2.0, Y => G.Y + G.Height / 2.0);
      end;
      Adi.Widget.Build_Items (+W);
      Expect_Pixel (2, 5, Red, ":hover changes a fill");
      Expect_Drawn (":hover");
      Assert (Item_Image /= First_Image, "and the image with it");
      Adi.Widget.Set_Hovered (+W, False);
      Adi.Widget.Build_Items (+W);
      Expect_Pixel (2, 5, Black, "and back");
      Assert (Item_Image = First_Image, "the image drawn before, kept");

      Lay_Out ("<style>a:hover { color: #ff0000 }</style><p><a href='#x'>go</a></p>"
               & SVG (Halves ("", "")));
      First_Image := Item_Image;
      Derived := T.Derived_Image_Count (W);
      Adi.Widget.Set_Hovered (+W);
      declare
         G : constant Adi.Core.Rectangle := T.Document_Link_Geometry (W, 1);
      begin
         Adi.Widget.On_Mouse_Move (+W, X => G.X + 2.0, Y => G.Y + G.Height / 2.0);
      end;
      Adi.Widget.Build_Items (+W);
      Assert (Item_Image = First_Image and then T.Derived_Image_Count (W) = Derived,
              "a hover that leaves the svg's text alone draws the same image");
      Adi.Widget.Set_Hovered (+W, False);

      Lay_Out ("<style>.c { fill: #ff0000 }</style>"
               & SVG ("<defs><path id='p' class='c' " & Left & "/><path id='q' " & Right & "/></defs>"
                      & "<use href='#p' fill='#0000ff'/><use xlink:href='#q' fill='#0000ff'/>"));
      Expect_Pixel (2, 5, Red, "an instance keeps what the referenced element declares");
      Expect_Pixel (7, 5, Blue, "and inherits the rest from its use");
      Assert (Has (Source, "xmlns:xlink=""http://www.w3.org/1999/xlink"""), "xlink declared where used");
   end Test_Sheets_And_State;

   procedure Test_Writing is
   begin
      Section ("what is written");

      Lay_Out ("<p>x<SVG WIDTH='10' HEIGHT='10' VIEWBOX='0 0 10 10'><RECT WIDTH='5' HEIGHT='10'"
               & " FILL='#00FF00'/></SVG></p>");
      Expect_Pixel (2, 5, Green, "names in any case draw, as HTML spells them");

      Lay_Out (SVG ("<foreignObject width='10' height='10'><div>html</div></foreignObject>"
                    & "<text>t</text><rect width='5' height='10' fill='#00ff00'/>"));
      Expect_Pixel (2, 5, Green, "what plutosvg cannot draw is left out");
      Assert (not Has (Source, "foreignObject") and then not Has (Source, "html")
              and then not Has (Source, "<text"), "foreignObject and text are not written: " & Source);

      Lay_Out (SVG ("<a href='#x'><path " & Left & " fill='#00ff00'/></a>"));
      Expect_Pixel (2, 5, Green, "an a draws as a g");

      Lay_Out (SVG ("<path d='M0 0H5&#10;V10&#9;H0Z' fill='#00ff00' data-x='&quot;&lt;'/>"));
      Expect_Pixel (2, 5, Green, "values are written as plutosvg reads them: references decoded");

      Lay_Out (SVG ("<defs><linearGradient id='g'><stop offset='0' style='stop-color: #00ff00 !important'/>"
                    & "</linearGradient></defs><rect width='10' height='10' fill='url(#g)'/>"));
      Expect_Pixel (5, 5, Green, "a stop's style attribute colour");

      Lay_Out ("<style>rect { fill: url(other.svg#g) #00ff00 }</style>"
               & SVG ("<rect width='10' height='10'/>"));
      Expect_Pixel (5, 5, Green, "a url() to another file is its fallback");

      Lay_Out ("<style>rect { fill: url('#a)b') #00ff00 }</style>" & SVG ("<rect width='10' height='10'/>"));
      Expect_Pixel (5, 5, Green, "a reference plutosvg cannot read is its fallback");

      Lay_Out ("<style>path { stroke: #0000ff; stroke-width: 0.2em; fill: none }</style>"
               & SVG ("<path d='M0 5H10'/>", " font-size='20'"));
      Assert (Has (Source, "stroke-width=""4"""), "font-size as a presentation attribute, a number as px: " & Source);

      Lay_Out ("<p>a<svg display='none' width='10' height='10'><rect width='10' height='10'/></svg>b</p>");
      Assert (Item_Image = Adi.Image.Null_Image_Handle, "display='none' on the svg hides it in the document");

      Lay_Out (SVG ("<rect id='a&quot; onload=&quot;x' width='5' height='10' fill='#00ff00'/>"
                    & "<path d='&lt;/svg&gt;&lt;rect/&gt;'/><use href='#q&quot; x=&quot;1'/>"));
      Expect_Pixel (2, 5, Green, "values holding quotes and markup draw");
      Assert (not Has (Source, "onload=""") and then not Has (Source, " x=""1""")
              and then Count (Source, "<rect") = 1 and then Count (Source, "</svg>") = 1
              and then Has (Source, "id=""a&quot; onload=&quot;x"""),
              "and make no attribute or element of their own: " & Source);

      Lay_Out (SVG ("<defs><rect id='a&amp;quot;b' width='10' height='10' fill='#00ff00'/></defs>"
                    & "<use href='#a&amp;quot;b'/>"));
      Expect_Pixel (5, 5, Green, "a reference written as an id is: " & Source);

      Lay_Out (SVG ("<defs><rect id='a' width='10' height='10' fill='red'/>"
                    & "<rect id='b' width='10' height='10' fill='#00ff00'/></defs>"
                    & "<use href='#b' xlink:href='#a'/>"));
      Expect_Pixel (5, 5, Green, "href wins over xlink:href");
      Lay_Out (SVG ("<defs><rect id='a' width='10' height='10' fill='red'/>"
                    & "<rect id='b' width='10' height='10' fill='#00ff00'/></defs>"
                    & "<use xlink:href='#a' href='#b'/>"));
      Expect_Pixel (5, 5, Green, "written in either order");

      Lay_Out (SVG ("<g opacity='0.5'>" & Halves ("fill='red' opacity='inherit'", "fill='red'") & "</g>"));
      Expect_Alpha (2, 5, 64, "opacity='inherit' takes the parent's opacity");
      Expect_Alpha (7, 5, 128, "which does not inherit by itself");
      Lay_Out (SVG ("<g style='display: contents'>" & Halves ("display='inherit'", "") & "</g>"));
      Expect_Pixel (2, 5, Clear, "display='inherit' takes the parent's display: contents, none on a path");
      Expect_Pixel (7, 5, Black, "which does not inherit by itself");

      Lay_Out (SVG ("<rect width='10' height='10' fill='url(#nothing)'/>"));
      Expect_Pixel (5, 5, Clear, "a url() naming nothing, without a fallback, paints none");

      Lay_Out ("<style>rect { stroke: red }</style>"
               & "<svg width='10' height='10'><rect width='10' height='10' fill='x' style='fill: url(#a)'/></svg>");
      Assert (Has (Source, "stroke=""#ff0000""") and then Has (Source, "fill=""url(#a)""")
              and then not Has (Source, "style="), "computed values as attributes: " & Source);
   end Test_Writing;

   procedure Test_Limits is
      Page : Unbounded_String;

      --  A dash list some 640 bytes long, which each path gets.
      Dashes : Unbounded_String;

      --  An svg of Count paths, its rect Rect wide.
      procedure Paths (Count : Natural; Rect : String := "10") is
      begin
         Append (Page, "<svg width='10' height='10' viewBox='0 0 10 10'><rect width='" & Rect & "' height='10'/>");
         for K in 1 .. Count loop
            Append (Page, "<path d='M0 0'/>");
         end loop;
         Append (Page, "</svg>");
      end Paths;

      Start : Ada.Calendar.Time;
      use type Ada.Calendar.Time;
   begin
      Section ("limits");
      for K in 1 .. Adi.CSS_Styles.Max_Dash_Array_Length loop
         Append (Dashes, (if K = 1 then "" else " ") & "1234567.5");
      end loop;

      Page := To_Unbounded_String ("<style>g { fill: #ff0000 }</style><svg width='10' height='10'>");
      for K in 1 .. HV.Max_Depth + 10 loop
         Append (Page, "<g>");
      end loop;
      Append (Page, "<rect width='10' height='10'/>");
      Append (Page, "</svg>");
      Lay_Out (To_String (Page));
      Assert (T.Drawn_From_Nodes (W, 1), "an svg Max_Depth deep is drawn from its nodes");

      Page := To_Unbounded_String ("<style>path { fill: #ff0000; stroke: blue; stroke-width: 2 }</style>");
      Paths (20_000);
      Start := Ada.Calendar.Clock;
      Lay_Out (To_String (Page));
      Assert (T.Drawn_From_Nodes (W, 1) and then Item_Image /= Adi.Image.Null_Image_Handle,
              "20,000 styled elements are drawn from their nodes");
      Assert (Source'Length > 20_000 * 50 and then Has (Source, "<path d=""M0 0"" fill=""#ff0000"" stroke=""#0000ff"" stroke-width=""2""/>"),
              "each with its values:" & Source'Length'Image);
      --  No count sees drawing from nodes: a hang guard.
      Assert (Ada.Calendar.Clock - Start < Hang_Guard, "within the hang guard");

      --  Some 13,500 paths of 640 bytes each: past Max_SVG_Text
      --  written, a few hundred kilobytes as written.
      Page := Null_Unbounded_String;
      Append (Page, "<style>path { stroke-dasharray: ");
      Append (Page, Dashes);
      Append (Page, " }</style>");
      Paths (HV.Max_SVG_Text / 620);
      Lay_Out (To_String (Page));
      Assert (not T.Drawn_From_Nodes (W, 1) and then Item_Image /= Adi.Image.Null_Image_Handle,
              "past Max_SVG_Text written, it is drawn from its source");
      Expect_Drawn ("past the budget");
      Expect_Pixel (5, 5, Black, "as written");

      --  Two of some 5 MiB written each: the first adds what the layout's
      --  budget for additions takes, the second is drawn as written.
      Page := Null_Unbounded_String;
      Append (Page, "<style>path { stroke-dasharray: ");
      Append (Page, Dashes);
      Append (Page, " }</style>");
      Paths (HV.Max_Pass_SVG_Added * 5 / 8 / 640);
      Paths (HV.Max_Pass_SVG_Added * 5 / 8 / 640, Rect => "9");
      Lay_Out (To_String (Page));
      Assert (T.Drawn_From_Nodes (W, 1), "the first is drawn from its nodes");
      Assert (not T.Drawn_From_Nodes (W, 2) and then Item_Image (2) /= Adi.Image.Null_Image_Handle,
              "the second, past what the layout may add, from its source, and drawn");
      Expect_Drawn ("the second", K => 2);

      --  Forty alike, some 1 MiB written each: the texts kept stop at
      --  Max_SVG_Text_Total, and the rest are drawn from their source.
      Page := Null_Unbounded_String;
      Append (Page, "<style>path { stroke-dasharray: ");
      Append (Page, Dashes);
      Append (Page, " }</style>");
      for K in 1 .. 40 loop
         Paths (2 ** 20 / 640);
      end loop;
      Lay_Out (To_String (Page));
      Assert (T.SVG_Text_Bytes (W) <= HV.Max_SVG_Text_Total
              and then T.SVG_Text_Bytes (W) > HV.Max_SVG_Text_Total / 2,
              "the texts kept stay within Max_SVG_Text_Total:" & T.SVG_Text_Bytes (W)'Image);
      Assert (T.Drawn_From_Nodes (W, 1), "the first is drawn from its nodes");
      Assert (not T.Drawn_From_Nodes (W, 40) and then Item_Image (40) /= Adi.Image.Null_Image_Handle,
              "the last, past the total, from its source, and drawn");
      Expect_Drawn ("the last", K => 40);
   end Test_Limits;

   Regular : Adi.CSS_Styles.Font_Handle;
begin
   Start_Suite ("html_view_svg_paint_test");
   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Regular := Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf");
   Adi.Font.Set_Default_Font (Regular);
   W := HV.Create_Handle;

   Test_Paint;
   Test_Stroke;
   Test_Sheets_And_State;
   Test_Writing;
   Test_Limits;

   Finish;
end Html_View_Svg_Paint_Test;
