pragma Ada_2022;

with Ada.Calendar;
with Ada.Characters.Handling;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.Font;
with Adi.SDL;
with Adi.SDL.TTF;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support;          use Test_Support;

--  Inline svg content as document nodes: HTML's foreign-content rules
--  (SVG name tables, self-closing tags, CDATA, breakout tags, integration
--  points, attributes), what the nodes cost against the view's limits,
--  everything that leaves them out of HTML processing, and the source
--  the svg is drawn from.
procedure Html_View_Svg_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Widget.Item_Kind;

   W : HV.Html_View_Handle;

   LF : constant Character := ASCII.LF;

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   function Count_Text (Needle : String) return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item
              and then Ada.Strings.Fixed.Index (To_String (It.Text_Content), Needle) > 0
            then
               N := N + 1;
            end if;
         end;
      end loop;
      return N;
   end Count_Text;

   function Shown (Needle : String) return Boolean is (Count_Text (Needle) > 0);

   function Images return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         if Adi.Widget.Get_Item (+W, I).Kind = Adi.Widget.Image_Item then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Images;

   function Tree return String is (T.Document_Tree (W));

   procedure Expect_Tree (HTML, Expected, What : String) is
   begin
      Lay_Out (HTML);
      Assert (Tree = Expected, What & ":" & LF & Tree & "expected:" & LF & Expected);
   end Expect_Tree;

   function Rules (Id : String; Found : out Boolean) return Style_Rules is
     (T.Element_Rules (W, Id, Found));

   function Has_Cascade (Id : String) return Boolean is
      Found  : Boolean;
      Unused : constant Style_Rules := Rules (Id, Found);
   begin
      return Found;
   end Has_Cascade;

   function Colored (Id : String) return Boolean is
      Found : Boolean;
      R     : constant Style_Rules := Rules (Id, Found);
   begin
      return Found and then Opt_Text_Color.Is_Set (R.Color);
   end Colored;

   ---------------------------------------------------------------------------

   procedure Test_Tables is
      Tags : constant String :=
        "altGlyph altGlyphDef altGlyphItem animateColor animateMotion animateTransform "
        & "clipPath feBlend feColorMatrix feComponentTransfer feComposite feConvolveMatrix "
        & "feDiffuseLighting feDisplacementMap feDistantLight feDropShadow feFlood feFuncA "
        & "feFuncB feFuncG feFuncR feGaussianBlur feImage feMerge feMergeNode feMorphology "
        & "feOffset fePointLight feSpecularLighting feSpotLight feTile feTurbulence "
        & "foreignObject glyphRef linearGradient radialGradient textPath";
      Attributes : constant String :=
        "attributeName attributeType baseFrequency baseProfile calcMode clipPathUnits "
        & "diffuseConstant edgeMode filterUnits glyphRef gradientTransform gradientUnits "
        & "kernelMatrix kernelUnitLength keyPoints keySplines keyTimes lengthAdjust "
        & "limitingConeAngle markerHeight markerUnits markerWidth maskContentUnits maskUnits "
        & "numOctaves pathLength patternContentUnits patternTransform patternUnits pointsAtX "
        & "pointsAtY pointsAtZ preserveAlpha preserveAspectRatio primitiveUnits refX refY "
        & "repeatCount repeatDur requiredExtensions requiredFeatures specularConstant "
        & "specularExponent spreadMethod startOffset stdDeviation stitchTiles surfaceScale "
        & "systemLanguage tableValues targetX targetY textLength viewBox viewTarget "
        & "xChannelSelector yChannelSelector zoomAndPan";

      --  Each word of List, lower case, maps to itself as written.
      procedure Check (List : String; Count : Natural; Is_Tag : Boolean) is
         First : Positive := List'First;
         Seen  : Natural := 0;
      begin
         for K in List'Range loop
            if K = List'Last or else List (K + 1) = ' ' then
               declare
                  Word  : constant String := List (First .. K);
                  Lower : constant String := Ada.Characters.Handling.To_Lower (Word);
                  Got   : constant String :=
                    (if Is_Tag then T.SVG_Tag_Name (Lower) else T.SVG_Attribute_Name (Lower));
               begin
                  Assert (Got = Word, Lower & " is " & Word & ", got " & Got);
                  Seen := Seen + 1;
               end;
               First := K + 2;
            end if;
         end loop;
         Assert (Seen = Count, "the table has" & Count'Image & " entries:" & Seen'Image);
      end Check;
   begin
      Section ("SVG name tables");
      Check (Tags, 37, Is_Tag => True);
      Check (Attributes, 58, Is_Tag => False);
      Assert (T.SVG_Tag_Name ("path") = "path" and then T.SVG_Tag_Name ("lineargradientx") = "lineargradientx",
              "other tag names stay as they are");
      Assert (T.SVG_Attribute_Name ("fill") = "fill" and then T.SVG_Attribute_Name ("viewboxes") = "viewboxes",
              "other attribute names stay as they are");

      Section ("foreign attributes");
      Assert (T.Foreign_Attribute_Namespace ("xlink:href") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:actuate") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:arcrole") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:role") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:show") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:title") = "XLINK_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xlink:type") = "XLINK_NAMESPACE",
              "the xlink attributes are XLink's");
      Assert (T.Foreign_Attribute_Namespace ("xml:lang") = "XML_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xml:space") = "XML_NAMESPACE",
              "xml:lang and xml:space are XML's");
      Assert (T.Foreign_Attribute_Namespace ("xmlns") = "XMLNS_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xmlns:xlink") = "XMLNS_NAMESPACE",
              "xmlns and xmlns:xlink are XMLNS's");
      Assert (T.Foreign_Attribute_Namespace ("xlink:foo") = "NO_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("href") = "NO_NAMESPACE"
              and then T.Foreign_Attribute_Namespace ("xml:base") = "NO_NAMESPACE",
              "others have none");

      Section ("breakout tags");
      declare
         Names : constant String :=
           "b big blockquote body br center code dd div dl dt em embed h1 h2 h3 h4 h5 h6 head hr i img"
           & " li listing menu meta nobr ol p pre ruby s small span strong strike sub sup table tt u ul var";
         First : Positive := Names'First;
         Count : Natural := 0;
      begin
         for K in Names'Range loop
            if K = Names'Last or else Names (K + 1) = ' ' then
               Assert (T.Breaks_Out (Names (First .. K), Names (First .. K)), Names (First .. K) & " breaks out");
               Count := Count + 1;
               First := K + 2;
            end if;
         end loop;
         Assert (Count = 44, "44 names:" & Count'Image);
      end;
      Assert (not T.Breaks_Out ("path", "path") and then not T.Breaks_Out ("a", "a")
              and then not T.Breaks_Out ("title", "title") and then not T.Breaks_Out ("h7", "h7")
              and then not T.Breaks_Out ("style", "style"),
              "SVG names and others do not");
      Assert (T.Breaks_Out ("font", "font color=red") and then T.Breaks_Out ("font", "font FACE='x'")
              and then T.Breaks_Out ("font", "font size=3"),
              "font with color, face or size does");
      Assert (not T.Breaks_Out ("font", "font") and then not T.Breaks_Out ("font", "font x=1"),
              "font without them does not");
   end Test_Tables;

   procedure Test_Foreign_Tag is
      procedure Expect (Raw, Attributes : String; Self_Closing : Boolean) is
         Got   : Unbounded_String;
         Slash : Boolean;
      begin
         T.Read_Foreign_Tag (Raw, Got, Slash);
         Assert (To_String (Got) = Attributes and then Slash = Self_Closing,
                 "<" & Raw & ">: [" & To_String (Got) & "]" & Slash'Image);
      end Expect;
   begin
      Section ("foreign start tags");
      Expect ("path d=""M0 0"" FILL='red'", " d=""M0 0"" fill=""red""", False);
      Expect ("path d=""a""/", " d=""a""", True);
      Expect ("path d=a/", " d=""a/""", False);
      Expect ("path d=a /", " d=""a""", True);
      Expect ("path/", "", True);
      Expect ("svg /", "", True);
      Expect ("g/x", " x=""""", False);
      Expect ("g a/b", " a="""" b=""""", False);
      Expect ("rect VIEWBOX=""0 0 1 1"" viewbox=""x""", " viewBox=""0 0 1 1""", False);
      Expect ("a xlink:href=""#x"" XLink:Href=""y""", " xlink:href=""#x""", False);
      Expect ("g hidden", " hidden=""""", False);
      Expect ("g a = 'b' c", " a=""b"" c=""""", False);
      Expect ("text title=""a &amp; b &lt; &quot;q&quot; &#x41; &copy; &bogus;""",
              " title=""a &amp; b &lt; &quot;q&quot; A " & Character'Val (16#C2#) & Character'Val (16#A9#)
              & " &amp;bogus;""", False);
      Expect ("g d=""1" & LF & "2" & ASCII.HT & "3>""", " d=""1&#10;2&#9;3&gt;""", False);
      Expect ("g d=""a" & ASCII.NUL & "b""",
              " d=""a" & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#) & "b""",
              False);
      Expect ("g =x", " =x=""""", False);
      Expect ("g a=""1""b=""2""", " a=""1"" b=""2""", False);
   end Test_Foreign_Tag;

   procedure Test_Tree is
   begin
      Section ("svg content as nodes");
      Expect_Tree
        ("<p>a<svg viewbox=""0 0 1 1""><lineargradient id=g><stop offset=0 /></lineargradient>"
         & "<path d='M0'/>t</svg>b</p>",
         "<p>" & LF
         & "  ""a""" & LF
         & "  <svg:svg viewBox=""0 0 1 1"">" & LF
         & "    <svg:linearGradient id=""g""> ^" & LF
         & "      <svg:stop offset=""0""> ^" & LF
         & "    <svg:path d=""M0""> ^" & LF
         & "    ""t"" ^" & LF
         & "  ""b""" & LF,
         "elements and text under the svg, names adjusted");

      Expect_Tree
        ("<SVG VIEWBOX='0 0 2 2' PreserveAspectRatio=none><FOREIGNOBJECT/><LinearGradient/>"
         & "<Path/></SVG>",
         "<svg:svg viewBox=""0 0 2 2"" preserveAspectRatio=""none"">" & LF
         & "  <svg:foreignObject> ^" & LF
         & "  <svg:linearGradient> ^" & LF
         & "  <svg:path> ^" & LF,
         "names in any case");

      Expect_Tree
        ("<svg><g/><circle/><rect></rect><link/><img2/></svg>",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF
         & "  <svg:circle> ^" & LF
         & "  <svg:rect> ^" & LF
         & "  <svg:link> ^" & LF
         & "  <svg:img2> ^" & LF,
         "/> closes an element in foreign content");

      Expect_Tree
        ("<svg><link><g></g></link></svg>",
         "<svg:svg>" & LF
         & "  <svg:link> ^" & LF
         & "    <svg:g> ^" & LF,
         "an HTML void name is no void element there");

      Expect_Tree
        ("<svg><svg><g></g></svg><rect/></svg><p>after</p>",
         "<svg:svg>" & LF
         & "  <svg:svg> ^" & LF
         & "    <svg:g> ^" & LF
         & "  <svg:rect> ^" & LF
         & "<p>" & LF
         & "  ""after""" & LF,
         "svg inside svg");

      Expect_Tree
        ("<svg><text x=""1"" data-t=""&lt;&amp;&#65;"">a &amp; b</text></svg>",
         "<svg:svg>" & LF
         & "  <svg:text x=""1"" data-t=""&lt;&amp;A""> ^" & LF
         & "    ""a & b"" ^" & LF,
         "character references decoded in attributes and text");

      Expect_Tree
        ("<svg>" & LF & "  <g>" & ASCII.NUL & "</g></svg>",
         "<svg:svg>" & LF
         & "  """ & LF & "  "" ^" & LF
         & "  <svg:g> ^" & LF
         & "    """ & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#) & """ ^" & LF,
         "white space is text; NUL is U+FFFD");

      Section ("CDATA");
      Expect_Tree
        ("<svg><style><![CDATA[a<b>&amp;]]></style></svg>",
         "<svg:svg>" & LF
         & "  <svg:style> ^" & LF
         & "    ""a<b>&amp;"" ^" & LF,
         "CDATA in svg is text as written");
      Expect_Tree
        ("<p><![CDATA[x]]>y</p>",
         "<p>" & LF
         & "  ""y""" & LF,
         "in HTML it is a bogus comment");
      Expect_Tree
        ("<svg><![CDATA[abc",
         "<svg:svg>" & LF
         & "  ""abc"" ^" & LF,
         "an unclosed one runs to the end");
      Expect_Tree
        ("<svg><foreignObject><![CDATA[fo]]></foreignObject></svg>",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    ""fo"" ^" & LF,
         "in an integration point it is CDATA too");

      Section ("breakout");
      Expect_Tree
        ("<svg><g><circle/><p>hi</p></svg>after",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF
         & "    <svg:circle> ^" & LF
         & "<p>" & LF
         & "  ""hi""" & LF
         & """after""" & LF,
         "a p start tag ends the svg");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><g><circle/></g></svg>",
              "which is drawn from what it held, closed: " & T.Inline_SVG_Source (W, 1));
      Expect_Tree
        ("<svg><font>x</font><font size=3>y</font></svg>",
         "<svg:svg>" & LF
         & "  <svg:font> ^" & LF
         & "    ""x"" ^" & LF
         & "<font size=3>" & LF
         & "  ""y""" & LF,
         "font breaks out with size");
      Expect_Tree
        ("<p>a<svg><g></p>b",
         "<p>" & LF
         & "  ""a""" & LF
         & "  <svg:svg>" & LF
         & "    <svg:g> ^" & LF
         & """b""" & LF,
         "so does a p end tag");
      Expect_Tree
        ("<svg><g></br>x",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF
         & """x""" & LF,
         "and a br end tag");
      Expect_Tree
        ("<svg><foreignObject><svg><g><div>d</div></g></svg></foreignObject></svg>",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    <svg:svg> ^" & LF
         & "      <svg:g> ^" & LF
         & "    <div> ^" & LF
         & "      ""d"" ^" & LF,
         "down to an integration point");
      Expect_Tree
        ("<div><svg><g></div>x",
         "<div>" & LF
         & "  <svg:svg>" & LF
         & "    <svg:g> ^" & LF
         & """x""" & LF,
         "an HTML end tag closes the svg in it");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><g></g></svg>",
              "which is closed: " & T.Inline_SVG_Source (W, 1));
      Expect_Tree
        ("<svg><g></circle></g>x</svg>y",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF
         & "  ""x"" ^" & LF
         & """y""" & LF,
         "an end tag matching nothing is ignored");

      Section ("integration points");
      Expect_Tree
        ("<svg><foreignObject><div>in <b>html</b></div></foreignObject>"
         & "<desc>d <i>e</i></desc><title>t</title></svg>",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    <div> ^" & LF
         & "      ""in "" ^" & LF
         & "      <b> ^" & LF
         & "        ""html"" ^" & LF
         & "  <svg:desc> ^" & LF
         & "    ""d "" ^" & LF
         & "    <i> ^" & LF
         & "      ""e"" ^" & LF
         & "  <svg:title> ^" & LF
         & "    ""t"" ^" & LF,
         "foreignObject, desc and title hold HTML");
      Expect_Tree
        ("<svg><foreignObject><div></svg>x",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    <div> ^" & LF
         & "      ""x"" ^" & LF,
         "an svg end tag in HTML inside one is ignored");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><foreignObject><div></svg>x</div></foreignObject></svg>",
              "the svg ends with the source: " & T.Inline_SVG_Source (W, 1));
      Expect_Tree
        ("<svg><title><b>x</title>y</b></title></svg>z",
         "<svg:svg>" & LF
         & "  <svg:title> ^" & LF
         & "    <b> ^" & LF
         & "      ""x"" ^" & LF
         & "      ""y"" ^" & LF
         & """z""" & LF,
         "an HTML end tag stops at the integration point");
      Expect_Tree
        ("<ul><li>a<svg><foreignObject><li>x</li></foreignObject></svg></li><li>b</li></ul>",
         "<ul>" & LF
         & "  <li>" & LF
         & "    ""a""" & LF
         & "    <svg:svg>" & LF
         & "      <svg:foreignObject> ^" & LF
         & "        <li> ^" & LF
         & "          ""x"" ^" & LF
         & "  <li>" & LF
         & "    ""b""" & LF,
         "an li inside one closes no li outside");
      Expect_Tree
        ("<svg><foreignObject><svg><circle/></svg></foreignObject></svg>",
         "<svg:svg>" & LF
         & "  <svg:foreignObject> ^" & LF
         & "    <svg:svg> ^" & LF
         & "      <svg:circle> ^" & LF,
         "an svg inside one");
      Expect_Tree
        ("<svg><a href=""u""><text>t</text></a><script><![CDATA[a<b]]></script></svg>",
         "<svg:svg>" & LF
         & "  <svg:a href=""u""> ^" & LF
         & "    <svg:text> ^" & LF
         & "      ""t"" ^" & LF
         & "  <svg:script> ^" & LF
         & "    ""a<b"" ^" & LF,
         "a, script and style are SVG elements");
      Expect_Tree
        ("<svg><g>",
         "<svg:svg>" & LF
         & "  <svg:g> ^" & LF,
         "an svg open at the end");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><g></g></svg>",
              "is closed: " & T.Inline_SVG_Source (W, 1));
   end Test_Tree;

   procedure Test_Source is
      Plain : constant String :=
        "<svg width=""20"" height=""10"" viewBox=""0 0 20 10""><rect width=""20"" height=""10"" "
        & "fill=""#336699""/></svg>";
   begin
      Section ("the source an svg is drawn from");
      Lay_Out ("<p>x " & Plain & " y</p>");
      Assert (T.Inline_SVG_Source (W, 1) = Plain, "its source as written: " & T.Inline_SVG_Source (W, 1));
      Assert (Images = 1, "drawn");
      Lay_Out ("<p><svg/></p>");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg xmlns=""http://www.w3.org/2000/svg""></svg>",
              "a self-closed one draws an empty svg");
      Lay_Out ("<p><svg width=10 height=10><g><rect width=10 height=10></svg></p>");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg width=10 height=10><g><rect width=10 height=10></svg>",
              "one ended by its own end tag, as written: " & T.Inline_SVG_Source (W, 1));
      Lay_Out ("<p><svg width='4' height='4'><!-- </svg> --><rect width='4' height='4'/></svg>z</p>");
      Assert (Shown ("z") and then Images = 1, "a comment is passed over");
      Lay_Out ("<p><svg width='4' height='4'><style><![CDATA[</svg>]]></style><rect width='4' height='4'/></svg>z</p>");
      Assert (T.Inline_SVG_Source (W, 1)
                = "<svg width='4' height='4'><style><![CDATA[</svg>]]></style><rect width='4' height='4'/></svg>",
              "an end tag in CDATA ends nothing: " & T.Inline_SVG_Source (W, 1));
      Lay_Out ("<p><svg width='4' height='4'><rect width='4' height='4'/><p>q</p></p>");
      Assert (Images = 1 and then Shown ("q"), "one a breakout tag ends draws, and what follows shows");
   end Test_Source;

   procedure Test_Exclusions is
      Hebrew : constant String :=
        [Character'Val (16#D7#), Character'Val (16#A9#), Character'Val (16#D7#), Character'Val (16#9C#)];
   begin
      Section ("svg content is no HTML");
      Lay_Out ("<p>a<svg width='10' height='10'><text>hidden</text><a href='x'><text>linked</text></a>"
               & "<foreignObject><div>fo1</div><a href='y'>zz1</a><br/><details><p>dd1</p></details>"
               & "</foreignObject></svg>b</p>");
      Assert (Images = 1, "the svg is one image");
      Assert (not Shown ("hidden") and then not Shown ("linked") and then not Shown ("fo1")
              and then not Shown ("zz1") and then not Shown ("Details") and then not Shown ("dd1"),
              "its text is not laid out");
      Assert (T.Document_Link_Count (W) = 0, "its links are no links");
      Assert (Ada.Strings.Fixed.Index (Tree, "summary") = 0, "a details in it is given no summary");

      Lay_Out ("<style>path::before, text::after, svg::before, foreignObject *::after,"
               & " svg::after { content: 'GEN'; } p::before { content: 'PB'; }</style>"
               & "<p><svg width='10' height='10'><text>t</text><path d='M0 0'/>"
               & "<foreignObject><div>xx1</div></foreignObject></svg></p>");
      Assert (not Shown ("GEN"), "no ::before or ::after of the svg or in it");
      Assert (Shown ("PB"), "but HTML elements have theirs");

      Lay_Out ("<p>x<svg style='display: contents' width='10' height='10'><text>c1</text>"
               & "<foreignObject><span>c2</span></foreignObject></svg></p>");
      Assert (not Shown ("c1") and then not Shown ("c2") and then Images = 0,
              "display: contents on an svg is display: none");
      Lay_Out ("<div style='display: flex'><svg style='display: contents'><text>c3</text></svg><span>yy3</span></div>"
               & "<div style='display: grid'><svg style='display: contents'><text>c4</text></svg></div>"
               & "<div style='position: relative'><svg style='display: contents'>"
               & "<g style='position: absolute'><text>c5</text></g></svg></div>"
               & "<p dir='rtl'>a<svg style='display: contents'><text>c6</text></svg></p>");
      Assert (not Shown ("c3") and then not Shown ("c4") and then not Shown ("c5") and then not Shown ("c6")
              and then Shown ("yy3"),
              "in flex, grid, positioned and bidi content too");

      Lay_Out ("<style>rect { display: block; color: red; } #x { color: red; }</style>"
               & "<svg width='10' height='10'><rect id='r1' width='10' height='10'/></svg><p id='x'>t</p>");
      Assert (not Has_Cascade ("r1") and then Has_Cascade ("x"),
              "svg content keeps no cascade of its own: default sheet, hints and rules alike");

      Lay_Out ("<svg><style>p { color: red; }</style></svg><p id='x'>t</p>");
      Assert (Colored ("x"), "an svg's style element is a sheet of the document");

      --  A body start tag in an integration point is read as HTML's: it
      --  gives the document's body the attributes it lacks.
      Lay_Out ("<svg><foreignObject><body link='#ff0000'></body></foreignObject></svg>"
               & "<p><a id='l' href='u'>L</a></p>");
      Assert (Colored ("l"), "a body in it adds its attributes to the document's");

      Lay_Out ("<ol><li>one</li><li>a<svg><foreignObject><ol><li>xx2</li><li>yy2</li></ol></foreignObject></svg></li>"
               & "<li>three</li></ol>");
      Assert (Shown ("3.") and then not Shown ("xx2") and then not Shown ("yy2"),
              "lists in it number nothing");

      Lay_Out ("<table><tr><td><svg width='10' height='10'><foreignObject><table><tr><td>cell</td></tr>"
               & "</table></foreignObject></svg>outer</td></tr></table>");
      Assert (not Shown ("cell") and then Shown ("outer"), "tables in it are not laid out");

      Section ("bidi");
      Lay_Out ("<p>abc<svg width='10' height='10'><text>" & Hebrew & "</text></svg></p>");
      Assert (HV.Statistics (W).Bidi_Blocks = 0, "right-to-left text in an svg asks for no reordering");
      Lay_Out ("<p>abc " & Hebrew & "</p>");
      Assert (HV.Statistics (W).Bidi_Blocks = 1, "as text outside it does");
      Lay_Out ("<p dir='auto' id='a'><svg width='10' height='10'><text>" & Hebrew & "</text></svg>abc</p>"
               & "<p dir='auto' id='b'><svg width='10' height='10'><style>p{}</style><script>x</script></svg>"
               & Hebrew & "</p>");
      declare
         Found_A, Found_B : Boolean;
         A : constant Style_Rules := Rules ("a", Found_A);
         B : constant Style_Rules := Rules ("b", Found_B);
      begin
         Assert (Found_A and then Found_B, "both have a cascade");
         Assert (Opt_Direction.Is_Set (A.Direction) and then A.Direction.Value = Dir_RTL,
                 "dir=auto reads an svg's text, as HTML's contained text auto directionality does");
         Assert (Opt_Direction.Is_Set (B.Direction) and then B.Direction.Value = Dir_LTR,
                 "its style and script elements included, which are not HTML's");
      end;
   end Test_Exclusions;

   procedure Test_Selectors is
   begin
      Section ("selectors over svg content");
      Lay_Out ("<style>p:has(path) { color: red; } div:has(lineargradient) { color: red; }"
               & " i:has(circle) { color: red; } svg + i { color: blue; }</style>"
               & "<p id='p'><svg><path/></svg></p><div id='d'><svg><linearGradient/></svg></div>"
               & "<p><svg><g/></svg><i id='i'>x</i></p>");
      Assert (Colored ("p"), ":has() sees svg content");
      Assert (Colored ("d"), "type names match in any case");
      Assert (Colored ("i"), "HTML siblings of the svg are as before");
      --  min-width: an outer svg's width attribute is its width (SVG 2 8.2).
      Lay_Out ("<style>svg:empty { min-width: 5px; }</style>"
               & "<svg id='full' width='10' height='10'><rect/></svg><svg id='empty' width='10' height='10'></svg>");
      declare
         Found_F, Found_E : Boolean;
         Full  : constant Style_Rules := Rules ("full", Found_F);
         Empty : constant Style_Rules := Rules ("empty", Found_E);
      begin
         Assert (Found_F and then Found_E, "both svgs have a cascade");
         Assert (not Opt_Size.Is_Set (Full.Min_Width) and then Opt_Size.Is_Set (Empty.Min_Width),
                 ":empty holds only for an svg without content");
      end;
   end Test_Selectors;

   procedure Test_Limits is
      Page : Unbounded_String;
   begin
      Section ("limits");
      for K in 1 .. HV.Max_Document_Nodes + 10 loop
         Append (Page, "<g/>");
      end loop;
      Page := "<p>x</p><svg width='4' height='4'>" & Page & "</svg><style>p { color: red; }</style><p id='y'>y</p>";
      Lay_Out (To_String (Page));
      Assert (HV.Statistics (W).Nodes = HV.Max_Document_Nodes,
              "svg content counts toward Max_Document_Nodes:" & HV.Statistics (W).Nodes'Image);
      Assert (HV.Statistics (W).Sheet_Rules = 0, "and past it the parser reads no further");
      Assert (Shown ("x"), "what came before lays out");

      Page := Null_Unbounded_String;
      Append (Page, "<svg width='4' height='4'>");
      for K in 1 .. 1_000 loop
         Append (Page, "<g>");
      end loop;
      Append (Page, "<text>deep</text>");
      for K in 1 .. 1_000 loop
         Append (Page, "</g>");
      end loop;
      Append (Page, "</svg><p>after</p>");
      Lay_Out (To_String (Page));
      Assert (T.Tree_Depth (W) <= HV.Max_Depth, "svg content counts toward Max_Depth:" & T.Tree_Depth (W)'Image);
      Assert (Shown ("after") and then not Shown ("deep"), "the svg ends at its end tag");

      --  An svg past Max_Depth is not opened; its content goes nowhere.
      Page := Null_Unbounded_String;
      for K in 1 .. HV.Max_Depth + 10 loop
         Append (Page, "<div>");
      end loop;
      Append (Page, "<svg><text>leak</text><foreignObject><p>leak2</p><br></foreignObject></svg>after");
      Lay_Out (To_String (Page));
      Assert (not Shown ("leak") and then Shown ("after"), "an svg past Max_Depth leaks no text");

      Page := Null_Unbounded_String;
      for K in 1 .. HV.Max_Depth - 2 loop
         Append (Page, "<div>");
      end loop;
      Append (Page, "<svg width='4' height='4'><foreignObject><p>leak3</p></foreignObject></svg>after");
      Lay_Out (To_String (Page));
      Assert (not Shown ("leak3") and then Shown ("after"),
              "nor does an integration point past it");
      Assert (T.Tree_Depth (W) <= HV.Max_Depth, "within Max_Depth:" & T.Tree_Depth (W)'Image);

      declare
         Start : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         use type Ada.Calendar.Time;
      begin
         Page := Null_Unbounded_String;
         Append (Page, "<p>x</p><svg width='4' height='4'><path");
         for K in 1 .. 200_000 loop
            Append (Page, " a" & Ada.Strings.Fixed.Trim (K'Image, Ada.Strings.Left) & "=1 A1=2");
         end loop;
         Append (Page, "/></svg><p>after</p>");
         Lay_Out (To_String (Page));
         Assert (Shown ("after"), "a tag of 400,000 attributes, half duplicates, reads");
         --  No count sees the parser's work: a hang guard.
         Assert (Ada.Calendar.Clock - Start < Hang_Guard, "within the hang guard");
      end;
   end Test_Limits;


   procedure Test_Review is
      FF   : constant Character := ASCII.FF;
      A_Up : constant String := [Character'Val (16#C3#), Character'Val (16#80#)];  --  À
      A_Lo : constant String := [Character'Val (16#C3#), Character'Val (16#A0#)];  --  à
      Page : Unbounded_String;
   begin
      Section ("closing an svg's source");
      --  Two g levels past Max_Depth, then a breakout tag.
      Page := Null_Unbounded_String;
      for K in 1 .. HV.Max_Depth - 3 loop
         Append (Page, "<div>");
      end loop;
      Append (Page, "<svg><g><g><g><rect/><p>after</p>");
      Lay_Out (To_String (Page));
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><g><g><g><rect/></g></g></g></svg>",
              "a breakout closes the levels past Max_Depth too: " & T.Inline_SVG_Source (W, 1));
      Assert (Shown ("after"), "and what follows shows");

      --  One g open past those divs, the rest left unopened: an end tag
      --  closes the innermost of its name and kind (SVG, or HTML in an
      --  integration point), in any case, and not one whose name hashes
      --  alike (Ada.Strings.Hash: "x@a@z", "xaba;").
      declare
         Divs : Unbounded_String;

         procedure Closed (Content, Expected, What : String) is
         begin
            Lay_Out (To_String (Divs & "<svg><g>" & Content));
            Assert (T.Inline_SVG_Source (W, 1) = "<svg><g>" & Content & Expected & "</g></svg>",
                    What & ": " & T.Inline_SVG_Source (W, 1));
         end Closed;
      begin
         for K in 1 .. HV.Max_Depth - 3 loop
            Append (Divs, "<div>");
         end loop;
         Closed ("<x@a@z></xaba;>", "</x@a@z>", "an end tag past Max_Depth closes no name hashing alike");
         Closed ("<G><g><G></g>", "</g></G>", "each end tag of a name left unopened several times closes one");
         Closed ("<G><g><G></G></G>", "</G>", "in any case");
         Closed ("<foreignObject><DIV><div></Div>", "</DIV></foreignObject>",
                 "HTML ones in an integration point, in any case");
         Closed ("<foreignObject><g></g>", "</foreignObject>",
                 "an HTML g in one closes, not an SVG g");
         Closed ("<G><foreignObject></FOREIGNOBJECT></g>", "",
                 "an integration point and the g around it close, in any case");
      end;

      Lay_Out ("<svg><lineargradient><stop/><p>x</p>");
      Assert (T.Inline_SVG_Source (W, 1) = "<svg><lineargradient><stop/></lineargradient></svg>",
              "end tags are spelled as their start tags: " & T.Inline_SVG_Source (W, 1));
      Lay_Out ("<SVG><G><foreignObject><DIV>");
      Assert (T.Inline_SVG_Source (W, 1) = "<SVG><G><foreignObject><DIV></DIV></foreignObject></G></SVG>",
              "at the end too: " & T.Inline_SVG_Source (W, 1));

      Section ("names");
      Expect_Tree
        ("<svg" & FF & "width='4'" & FF & "height='4'><rect/></svg>",
         "<svg:svg width=""4"" height=""4"">" & LF
         & "  <svg:rect> ^" & LF,
         "form feed ends a tag's name");
      Lay_Out ("<div" & FF & "id='d'>t</div>");
      Assert (Has_Cascade ("d"), "and separates attributes");
      Expect_Tree
        ("<svg><g" & A_Up & ">x</g" & A_Lo & ">y</svg>",
         "<svg:svg>" & LF
         & "  <svg:g" & A_Up & "> ^" & LF
         & "    ""x"" ^" & LF
         & "    ""y"" ^" & LF,
         "only ASCII letters fold: an end tag of another non-ASCII letter closes nothing");
      Expect_Tree
        ("<svg><g" & A_Up & ">x</G" & A_Up & ">y</svg>",
         "<svg:svg>" & LF
         & "  <svg:g" & A_Up & "> ^" & LF
         & "    ""x"" ^" & LF
         & "  ""y"" ^" & LF,
         "ASCII letters fold in any case");
      declare
         Got   : Unbounded_String;
         Slash : Boolean;
      begin
         T.Read_Foreign_Tag ("g D" & A_Up & "TA=1 d" & A_Up & "ta=2 d" & A_Lo & "ta=3", Got, Slash);
         Assert (To_String (Got) = " d" & A_Up & "ta=""1"" d" & A_Lo & "ta=""3""",
                 "attribute names fold ASCII letters alone: " & To_String (Got));
      end;

      Section ("an svg stays atomic");
      Lay_Out ("<p><svg style='display: table' width='10' height='10'><tr><td>cellx</td></tr></svg></p>"
               & "<ul><svg style='display: list-item' width='10' height='10'><text>li1</text></svg></ul>"
               & "<div style='display: flex'><svg style='display: flex' width='10' height='10'>"
               & "<text>fl1</text></svg></div>");
      Assert (Images = 3 and then not Shown ("cellx") and then not Shown ("li1") and then not Shown ("fl1"),
              "as a table, a list item or a flex container:" & Images'Image);

      Section ("HTML in an integration point");
      Lay_Out ("<svg><foreignObject><style>#x { color: red; }</style></foreignObject></svg><p id='x'>t</p>");
      Assert (Colored ("x"), "an HTML style element in one is a sheet of the document");

      Section ("end tag floods");
      declare
         --  Each end tag and list item is looked up by name: the parser's
         --  work (its share of Load_Work) lies from the work measured to a
         --  quarter above it, where a walk of the open elements for each
         --  would read about Max_Depth entries. Each flood is read with
         --  room for it, then at the default budget, which it is within, its
         --  load's work from what was measured to an eighth above it.
         function Parse_Work return Long_Long_Integer is
           (T.Load_Units (W, T.Parse_Share));

         function Within (Measured : Positive) return Boolean is
           (not T.Counts_Work
            or else (Parse_Work >= Long_Long_Integer (Measured)
            and then Parse_Work <= Long_Long_Integer (Measured + Measured / 4)));

         --  Page read under the default budget.
         procedure Within_Default (What : String; Measured : Long_Long_Integer) is
         begin
            T.Set_Work_Budget (W, 0);
            HV.Set_HTML (W, To_String (Page));
            declare
               Load : constant Long_Long_Integer := HV.Statistics (W).Load_Work;
            begin
               Assert (Load >= Measured and then Load <= Measured + Measured / 8
                       and then Load <= HV.Statistics (W).Work_Budget,
                       What & " is read within the default budget, its work from" & Measured'Image
                       & " to an eighth above it:" & Load'Image & " of" & HV.Statistics (W).Work_Budget'Image);
            end;
            T.Set_Work_Budget (W, 2 ** 40);
         end Within_Default;
      begin
         T.Set_Work_Budget (W, 2 ** 40);
         Page := Null_Unbounded_String;
         for K in 1 .. HV.Max_Depth loop
            Append (Page, "<div>");
         end loop;
         for K in 1 .. 100_000 loop
            Append (Page, "<b>");
         end loop;
         for K in 1 .. 175_000 loop
            Append (Page, "</x>");
         end loop;
         Append (Page, "flood1");
         Lay_Out (To_String (Page));
         --  Measured 1,450,257: 6 an end tag, 4 each b left unopened
         --  but the first, and one each element opened.
         Assert (Shown ("flood1") and then Within (1_450_257),
                 "175,000 unmatched end tags past 100,000 unopened HTML elements:"
                 & Parse_Work'Image & " parse work");
         Within_Default ("that flood", 17_488_224);

         Page := Null_Unbounded_String;
         for K in 1 .. HV.Max_Depth - 2 loop
            Append (Page, "<div>");
         end loop;
         Append (Page, "<svg width='4' height='4'>");
         for K in 1 .. 100_000 loop
            Append (Page, "<g>");
         end loop;
         for K in 1 .. 175_000 loop
            Append (Page, "</x>");
         end loop;
         Append (Page, "</svg>flood2");
         Lay_Out (To_String (Page));
         --  Measured 2,575,259: 13 an end tag, 3 each g left unopened but
         --  the first, and one each element opened.
         Assert (Shown ("flood2") and then Within (2_575_259),
                 "and past 100,000 unopened SVG elements:"
                 & Parse_Work'Image & " parse work");
         Within_Default ("that flood", 30_988_248);

         Page := Null_Unbounded_String;
         for K in 1 .. HV.Max_Depth loop
            Append (Page, "<div>");
         end loop;
         Append (Page, "<ul>");
         for K in 1 .. 100_000 loop
            Append (Page, "<b>");
         end loop;
         for K in 1 .. 100_000 loop
            Append (Page, "<li><i>");
         end loop;
         Append (Page, "flood3");
         Lay_Out (To_String (Page));
         --  Measured 5,200,245: 48 a list item but the first, 4 each b
         --  left unopened, and one each element opened.
         Assert (Shown ("flood3") and then Within (5_200_245),
                 "and 100,000 list items past 100,000 unopened elements:"
                 & Parse_Work'Image & " parse work");
         Within_Default ("that flood", 62_488_080);
         T.Set_Work_Budget (W, 0);
      end;
   end Test_Review;

   Regular : Adi.CSS_Styles.Font_Handle;
begin
   Start_Suite ("html_view_svg_test");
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

   Test_Tables;
   Test_Foreign_Tag;
   Test_Tree;
   Test_Source;
   Test_Exclusions;
   Test_Selectors;
   Test_Limits;
   Test_Review;

   Finish;
end Html_View_Svg_Test;
