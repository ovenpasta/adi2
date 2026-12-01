pragma Ada_2022;

with Ada.Calendar;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Adi.Core;
with Adi.HTML_Refresh;
with Adi.Widget;
with Adi.Widget.Html_View;
with Test_Support; use Test_Support;

--  A refresh's content as Adi.HTML_Refresh reads it; the refresh a
--  document declares, inside <noscript> or not, which the view reports
--  and does not follow; noscript content, shown as scripts never run;
--  and a link's media list.
procedure Html_View_Refresh_Test is

   package HV renames Adi.Widget.Html_View;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Core.Pixel_Type;
   use type Adi.Widget.Item_Kind;

   W : constant HV.Html_View_Handle := HV.Create_Handle;

   --  A 100,000-meta page Max_Depth deep parses in about 0.2 s; a walk
   --  of the open elements for each meta would make it quadratic.
   Max_Parse_Time : constant Duration := 2.0;

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   --  The text item reading Needle, or 0.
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

   function Shown (Needle : String) return Boolean is (Text_Item (Needle) > 0);

   function Refresh_Is (Seconds : Natural; URL : String) return Boolean is
      R : constant Adi.HTML_Refresh.Refresh := HV.Get_Refresh (W);
   begin
      return R.Present and then R.Seconds = Seconds and then To_String (R.URL) = URL;
   end Refresh_Is;

   function No_Refresh return Boolean is (not HV.Get_Refresh (W).Present);

   procedure Test_Parse is
      procedure Expect_Refresh (Content : String; Present : Boolean;
                                Seconds : Natural := 0; URL : String := "") is
         R : constant Adi.HTML_Refresh.Refresh := Adi.HTML_Refresh.Parse (Content);
      begin
         Assert (R.Present = Present
                  and then (not Present
                           or else (R.Seconds = Seconds and then To_String (R.URL) = URL)),
                 "refresh """ & Content & """: got " & R.Present'Image & R.Seconds'Image & " """
                 & To_String (R.URL) & """");
      end Expect_Refresh;
   begin
      Section ("refresh content, as HTML reads it");
      Expect_Refresh ("0; url=https://example.com/", True, 0, "https://example.com/");
      Expect_Refresh ("0;URL=https://e.example/", True, 0, "https://e.example/");
      Expect_Refresh ("0; Url = https://e.example/ ", True, 0, "https://e.example/");
      Expect_Refresh ("5", True, 5);
      Expect_Refresh ("  7  ", True, 7);
      Expect_Refresh ("5.5; url=x", True, 5, "x");
      Expect_Refresh (".5; url=x", True, 0, "x");
      Expect_Refresh ("1.2.3; url=a", True, 1, "a");
      Expect_Refresh ("3 , url = 'x y' trailing", True, 3, "x y");
      Expect_Refresh ("0; url=""q"" r", True, 0, "q");
      Expect_Refresh ("0; url='unterminated", True, 0, "unterminated");
      Expect_Refresh ("0; 'quoted' after", True, 0, "quoted");
      Expect_Refresh ("0; https://plain.example/", True, 0, "https://plain.example/");
      Expect_Refresh ("0; urx.html", True, 0, "urx.html");
      Expect_Refresh ("0; u.html", True, 0, "u.html");
      Expect_Refresh ("0; url", True, 0, "url");
      Expect_Refresh ("0,url=x", True, 0, "x");
      Expect_Refresh ("0 url=x", True, 0, "x");
      Expect_Refresh ("0;;url=x", True, 0, ";url=x");
      Expect_Refresh ("0; URL=", True, 0, "");
      Expect_Refresh ("0;", True, 0, "");
      Expect_Refresh ("99999999999999999999", True, Natural'Last);
      Expect_Refresh ("", False);
      Expect_Refresh ("   ", False);
      Expect_Refresh ("x", False);
      Expect_Refresh ("-1; url=x", False);
      Expect_Refresh ("0x; url=y", False);
      Expect_Refresh ("1e3", False);
      Expect_Refresh ("url=x", False);
      Assert (Adi.HTML_Refresh.Is_Refresh ("refresh")
              and then Adi.HTML_Refresh.Is_Refresh ("REFRESH")
              and then Adi.HTML_Refresh.Is_Refresh ("Refresh"),
              "refresh in any case");
      Assert (not Adi.HTML_Refresh.Is_Refresh (" refresh")
              and then not Adi.HTML_Refresh.Is_Refresh ("refresh2")
              and then not Adi.HTML_Refresh.Is_Refresh ("")
              and then not Adi.HTML_Refresh.Is_Refresh ("content-type"),
              "and nothing else");
         Expect_Refresh ("0; url=a" & ASCII.HT & "b" & ASCII.LF & "c" & ASCII.CR & "d", True, 0, "abcd");
      Expect_Refresh ("0; url='" & ASCII.LF & "x" & ASCII.HT & "'", True, 0, "x");
   end Test_Parse;

   procedure Test_Noscript is
   begin
      Section ("noscript is ordinary markup");
      Lay_Out ("<p>before</p><noscript><p>fallback</p><b>bold</b></noscript><p>after</p>");
      Assert (Shown ("before") and then Shown ("fallback") and then Shown ("after"),
              "noscript content shows");
      Assert (Shown ("bold"), "and its markup is parsed, not text");
      Assert (not Shown ("<b>bold</b>") and then not Shown ("<p>fallback</p>"),
              "no tag reads as text");
      Assert (Adi.Widget.Get_Item (+W, Text_Item ("fallback")).Geometry.Y
                > Adi.Widget.Get_Item (+W, Text_Item ("before")).Geometry.Y,
              "its paragraph is a block of its own");
      Lay_Out ("<html><head><noscript><style>p { color: red }</style></noscript></head>"
               & "<body><p>styled</p></body></html>");
      Assert (Shown ("styled") and then not Shown ("p { color: red }"),
              "a style sheet in a noscript in head is no content");
   end Test_Noscript;

   procedure Test_Refresh is
   begin
      Section ("a refresh is reported");
      Lay_Out ("<html><head><noscript><meta http-equiv=""refresh"" content=""0;URL=/l/?u=1"">"
               & "</noscript></head><body><p>moving</p></body></html>");
      Assert (Refresh_Is (0, "/l/?u=1"), "one inside noscript, as DuckDuckGo's");
      Assert (Shown ("moving"), "and the page shows: the view does not follow it");

      Lay_Out ("<meta http-equiv='REFRESH' content='5; url=""a.html""'><p>x</p>");
      Assert (Refresh_Is (5, "a.html"), "in any case, the URL quoted");

      Lay_Out ("<meta http-equiv=refresh content='0; url=/a?b=1&amp;c=2'>");
      Assert (Refresh_Is (0, "/a?b=1&c=2"), "references in the content are decoded");

      Lay_Out ("<body><p>x</p><meta http-equiv='refresh' content='3'></body>");
      Assert (Refresh_Is (3, ""), "one in the body, without a URL: a reload");

      Lay_Out ("<meta http-equiv='refresh' content='1; url=first'>"
               & "<meta http-equiv='refresh' content='0; url=second'>");
      Assert (Refresh_Is (1, "first"), "the first is the document's");

      Lay_Out ("<meta http-equiv='refresh' content='soon'>"
               & "<meta http-equiv='refresh' content='2; url=valid'>");
      Assert (Refresh_Is (2, "valid"), "the first whose content parses");

      Lay_Out ("<meta name='refresh' content='0; url=x'>"
               & "<meta http-equiv='content-type' content='0; url=y'>"
               & "<meta http-equiv='refresh'>"
               & "<meta content='0; url=z'>");
      Assert (No_Refresh, "only http-equiv refresh with a content declares one");

      Lay_Out ("<p>&lt;meta http-equiv='refresh' content='0; url=x'&gt;</p>"
               & "<script>document.write(""<meta http-equiv='refresh' content='0; url=y'>"")</script>"
               & "<!-- <meta http-equiv='refresh' content='0; url=z'> -->");
      Assert (No_Refresh, "nor one in text, a script or a comment");

      Lay_Out ("<meta http-equiv='refresh' content='0; url=x'>");
      Lay_Out ("<p>next</p>");
      Assert (No_Refresh, "a new document forgets the last one's");

      Lay_Out ("<meta http-equiv='refresh' content='0; url=x'>");
      HV.Clear (W);
      Assert (No_Refresh, "and so does Clear");

      Assert (not HV.Get_Refresh (HV.Null_Html_View_Handle).Present, "no view, no refresh");

      Lay_Out ("<meta http-equiv='refresh' content='4; url=first' content='0; url=second'>");
      Assert (Refresh_Is (4, "first"), "a duplicate attribute: the first counts");

      Lay_Out ("<meta data-http-equiv='refresh' content='0; url=x'>"
               & "<meta http-equiv='refresh' data-content='0; url=y'>");
      Assert (No_Refresh, "attribute names are whole, not suffixes");

      Lay_Out ("<template><meta http-equiv='refresh' content='0; url=t'></template>"
               & "<textarea><meta http-equiv='refresh' content='0; url=ta'></textarea>"
               & "<xmp><meta http-equiv='refresh' content='0; url=x'></xmp>"
               & "<noembed><meta http-equiv='refresh' content='0; url=n'></noembed>"
               & "<noframes><meta http-equiv='refresh' content='0; url=f'></noframes>"
               & "<iframe><meta http-equiv='refresh' content='0; url=i'></iframe>"
               & "<p>after</p>");
      Assert (No_Refresh, "none from inert content or text-only elements");
      Assert (Shown ("after"), "and what follows them is read");

      --  meta ends an svg's foreign content: it is the document's.
      Lay_Out ("<svg><meta http-equiv='refresh' content='0; url=s'></meta></svg>");
      Assert (Refresh_Is (0, "s"), "one in an svg breaks out of it and counts");
      Lay_Out ("<svg><desc><meta http-equiv='refresh' content='0; url=d'></desc></svg>");
      Assert (Refresh_Is (0, "d"), "and so does one in an integration point");

      Lay_Out ("<template><p>t</p></template>"
               & "<meta http-equiv='refresh' content='0; url=out'>");
      Assert (Refresh_Is (0, "out"), "one after them counts");
   end Test_Refresh;

   --  Many metas deep in the tree, inside an inert element or not,
   --  each answered in constant time.
   procedure Test_Many_Metas is
      Depth : constant := HV.Max_Depth - 6;
      Metas : constant := 100_000;

      function Page (Inert : Boolean) return String is
         S : Unbounded_String;
      begin
         for D in 1 .. Depth loop
            Append (S, "<div>");
         end loop;
         if Inert then
            Append (S, "<template>");
         end if;
         for M in 1 .. Metas loop
            Append (S, (if Inert then "<meta http-equiv=refresh content='0; url=x'>"
                        else "<meta http-equiv=refresh content='soon'>"));
         end loop;
         return To_String (S);
      end Page;

      procedure Time (Inert : Boolean; What : String) is
         Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;
         use type Ada.Calendar.Time;
      begin
         HV.Set_HTML (W, Page (Inert));
         declare
            Took : constant Duration := Ada.Calendar.Clock - Started;
         begin
            Put_Line ("  " & What & ":" & Duration'Image (Took) & " s");
            Assert (No_Refresh, What & ": none reported");
            Assert (Took < Max_Parse_Time, What & ": parsed in" & Duration'Image (Took) & " s");
         end;
      end Time;
   begin
      Section ("many metas, deep");
      Time (Inert => False, What => "100,000 metas that do not parse");
      Time (Inert => True, What => "100,000 refreshes in a template");
   end Test_Many_Metas;

   Asked : Unbounded_String;

   function On_Load_Resource (Self : HV.Html_View_Handle; URI : String) return String is
      pragma Unreferenced (Self);
   begin
      Append (Asked, URI & " ");
      return ".big { font-size: 40px; }";
   end On_Load_Resource;

   procedure Test_Media_List is
      function Big return Boolean is
        (Adi.Widget.Get_Item (+W, Text_Item ("text")).Geometry.Height > 30.0);
   begin
      Section ("a link's media list matches when one query does");
      HV.Set_On_Load_Resource (W, On_Load_Resource'Unrestricted_Access);

      Asked := Null_Unbounded_String;
      Lay_Out ("<link rel='stylesheet' href='a.css' media='handheld, all'><p class='big'>text</p>");
      Assert (To_String (Asked) = "a.css " and then Big,
              "handheld, all is fetched and applies: " & To_String (Asked));

      Asked := Null_Unbounded_String;
      Lay_Out ("<link rel='stylesheet' href='b.css' media='handheld'>"
               & "<link rel='stylesheet' href='c.css' media='tv, print'>"
               & "<link rel='stylesheet' href='d.css' media='only handheld'>"
               & "<p class='big'>text</p>");
      Assert (To_String (Asked) = "" and then not Big,
              "unknown and other media types alone match nothing: " & To_String (Asked));

      Asked := Null_Unbounded_String;
      Lay_Out ("<link rel='stylesheet' href='e.css' media='not handheld'>"
               & "<p class='big'>text</p>");
      Assert (To_String (Asked) = "e.css " and then Big, "not handheld matches");
      HV.Set_On_Load_Resource (W, null);
   end Test_Media_List;

begin
   Start_Suite ("HTML view refresh and noscript test");
   --  Made before Start_Suite set the tests' policy.
   HV.Set_Failure_Policy (W, HV.Propagate);

   Test_Parse;
   Test_Noscript;
   Test_Refresh;
   Test_Many_Metas;
   Test_Media_List;

   Finish;
end Html_View_Refresh_Test;
