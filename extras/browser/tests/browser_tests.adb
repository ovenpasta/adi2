--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;

with Browser_Pages; use Browser_Pages;
with Browser_URLs;  use Browser_URLs;

--  What the browser decides without a network or a window.
procedure Browser_Tests is

   Passed, Failed : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      if OK then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
         Put_Line ("[FAIL] " & What);
      end if;
   end Check;

   procedure Expect (Got, Want, What : String) is
   begin
      Check (Got = Want, What & ": got """ & Got & """, want """ & Want & """");
   end Expect;

   Base : constant String := "http://a/b/c/d;p?q";
begin
   --  RFC 3986, section 5.4.1 and 5.4.2.
   Expect (Resolve (Base, "g:h"), "g:h", "g:h");
   Expect (Resolve (Base, "g"), "http://a/b/c/g", "g");
   Expect (Resolve (Base, "./g"), "http://a/b/c/g", "./g");
   Expect (Resolve (Base, "g/"), "http://a/b/c/g/", "g/");
   Expect (Resolve (Base, "/g"), "http://a/g", "/g");
   Expect (Resolve (Base, "//g"), "http://g", "//g");
   Expect (Resolve (Base, "?y"), "http://a/b/c/d;p?y", "?y");
   Expect (Resolve (Base, "g?y"), "http://a/b/c/g?y", "g?y");
   Expect (Resolve (Base, "#s"), "http://a/b/c/d;p?q#s", "#s");
   Expect (Resolve (Base, "g#s"), "http://a/b/c/g#s", "g#s");
   Expect (Resolve (Base, ";x"), "http://a/b/c/;x", ";x");
   Expect (Resolve (Base, ""), "http://a/b/c/d;p?q", "empty");
   Expect (Resolve (Base, "."), "http://a/b/c/", ".");
   Expect (Resolve (Base, "./"), "http://a/b/c/", "./");
   Expect (Resolve (Base, ".."), "http://a/b/", "..");
   Expect (Resolve (Base, "../g"), "http://a/b/g", "../g");
   Expect (Resolve (Base, "../.."), "http://a/", "../..");
   Expect (Resolve (Base, "../../g"), "http://a/g", "../../g");
   Expect (Resolve (Base, "../../../g"), "http://a/g", "../../../g");
   Expect (Resolve (Base, "/./g"), "http://a/g", "/./g");
   Expect (Resolve (Base, "g."), "http://a/b/c/g.", "g.");
   Expect (Resolve (Base, "g/./h"), "http://a/b/c/g/h", "g/./h");
   Expect (Resolve (Base, "g/../h"), "http://a/b/c/h", "g/../h");
   Expect (Resolve (Base, "g;x=1/../y"), "http://a/b/c/y", "g;x=1/../y");
   Expect (Resolve (Base, "g?y/./x"), "http://a/b/c/g?y/./x", "g?y/./x");
   Expect (Resolve (Base, "  g  "), "http://a/b/c/g", "surrounding spaces");
   Expect (Resolve ("https://h", "a b"), "https://h/a%20b", "a space is encoded");
   Expect (Resolve ("https://h/", "caf" & Character'Val (16#C3#) & Character'Val (16#A9#)),
           "https://h/caf%C3%A9", "non-ASCII is encoded");

   Check (Is_Web ("https://example.com/"), "https is web");
   Check (Is_Web ("HTTP://example.com"), "the scheme's case does not matter");
   Check (not Is_Web ("file:///etc/passwd"), "file is not web");
   Check (not Is_Web ("javascript:alert(1)"), "javascript is not web");
   Check (not Is_Web ("data:text/html,x"), "data is not web");
   Check (not Is_Web ("https:///path"), "a URL without a host is not web");
   Expect (Scheme_Of ("JavaScript:x"), "javascript", "scheme of");

   Expect (From_Input ("example.com"), "https://example.com", "https is assumed");
   Expect (From_Input ("  http://example.com/a#f "), "http://example.com/a#f", "typed URL kept");
   Expect (From_Input ("not an address"), "", "spaces are no address");
   Expect (From_Input (""), "", "nothing is no address");
   Expect (Without_Fragment ("http://h/p#x"), "http://h/p", "without fragment");

   Expect (Escape ("<a href=""x"">&'</a>"),
           "&lt;a href=&quot;x&quot;&gt;&amp;&#39;&lt;/a&gt;", "escape");
   Check (Message_Page ("<b>", "<script>") /= ""
          and then (for all K in 1 .. Message_Page ("<b>", "<script>")'Length - 7 =>
                      Message_Page ("<b>", "<script>") (K .. K + 7) /= "<script>"),
          "a message page escapes what it is given");

   Expect (Media_Type_Of ("Text/HTML; charset=UTF-8"), "text/html", "media type");
   Expect (Charset_Of ("text/html; charset=""ISO-8859-1"""), "iso-8859-1", "charset");
   Expect (Charset_Of ("text/html"), "", "no charset");

   Expect (To_UTF8 ("caf" & Character'Val (16#E9#), "iso-8859-1"),
           "caf" & Character'Val (16#C3#) & Character'Val (16#A9#), "Latin-1 to UTF-8");
   Expect (To_UTF8 ("a" & Character'Val (16#FF#) & "b", ""),
           "a" & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#) & "b",
           "a byte that is no UTF-8 is replaced");
   Expect (To_UTF8 ("x" & Character'Val (16#C3#), "utf-8"),
           "x" & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#),
           "a truncated sequence is replaced");
   Expect (To_UTF8 (Character'Val (16#C0#) & Character'Val (16#80#), ""),
           Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#)
           & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#),
           "an overlong encoding is replaced");
   Expect (To_UTF8 ("a" & ASCII.NUL, ""),
           "a" & Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#),
           "NUL is replaced");
   Expect (To_UTF8 ("caf" & Character'Val (16#C3#) & Character'Val (16#A9#), ""),
           "caf" & Character'Val (16#C3#) & Character'Val (16#A9#), "UTF-8 is kept");

   Check (Sniff_Image (Character'Val (16#89#) & "PNG....", "image/png") = Raster, "PNG");
   Check (Sniff_Image ("GIF89a...", "image/gif") = Raster, "GIF");
   Check (Sniff_Image (Character'Val (16#FF#) & Character'Val (16#D8#) & Character'Val (16#FF#),
                       "image/jpeg") = Raster, "JPEG");
   Check (Sniff_Image ("  <svg/>", "image/svg+xml") = SVG, "SVG");
   Check (Sniff_Image ("GIF89a...", "image/png") = None, "a type its bytes deny");
   Check (Sniff_Image ("BM....", "image/bmp") = None, "a type not decoded");
   Check (Sniff_Image ("", "image/png") = None, "nothing");

   --  Sizes read from headers, before decoding.
   declare
      function BE32 (V : Natural) return String is
        [Character'Val (V / 2**24 mod 256), Character'Val (V / 2**16 mod 256),
         Character'Val (V / 256 mod 256), Character'Val (V mod 256)];
      function PNG (W, H : Natural) return String is
        (Character'Val (16#89#) & "PNG" & [1 .. 8 => 'x'] & "IHDR" & BE32 (W) & BE32 (H));
      function GIF (W, H : Natural) return String is
        ("GIF89a" & Character'Val (W mod 256) & Character'Val (W / 256)
         & Character'Val (H mod 256) & Character'Val (H / 256));
      function JPEG (W, H : Natural) return String is
        (Character'Val (16#FF#) & Character'Val (16#D8#)
         & Character'Val (16#FF#) & Character'Val (16#E0#) & Character'Val (0) & Character'Val (4) & "xx"
         & Character'Val (16#FF#) & Character'Val (16#C0#) & Character'Val (0) & Character'Val (17)
         & Character'Val (8)
         & Character'Val (H / 256) & Character'Val (H mod 256)
         & Character'Val (W / 256) & Character'Val (W mod 256) & "rest");
   begin
      Check (Size_Acceptable (PNG (1920, 1080), Raster), "a normal PNG");
      Check (not Size_Acceptable (PNG (30_000, 30_000), Raster), "a PNG bomb");
      Check (not Size_Acceptable (PNG (0, 10), Raster), "a PNG without width");
      Check (Size_Acceptable (GIF (640, 480), Raster), "a normal GIF");
      Check (Size_Acceptable (JPEG (4000, 3000), Raster), "a normal JPEG");
      Check (not Size_Acceptable (JPEG (65_000, 65_000), Raster), "a JPEG bomb");
      Check (not Size_Acceptable (Character'Val (16#FF#) & Character'Val (16#D8#) & "junk", Raster),
             "a JPEG without a frame");
      Check (Size_Acceptable ("<svg width='24' height='24'/>", SVG), "a small SVG");
      Check (not Size_Acceptable ("<svg width=""100000"" height=""10"">", SVG), "a huge SVG");
      Check (Size_Acceptable ("<svg width='100' height='100' viewBox='0 0 50000 50000'>", SVG),
             "a large viewBox at a small size");
      Check (not Size_Acceptable ("<svg viewBox='0 0 50000 50000'>", SVG),
             "a large viewBox without a size");
      Check (Size_Acceptable ("<?xml version='1.0'?>" & ASCII.LF & "<svg viewBox='0 0 24 24'>", SVG),
             "a declaration before the root");
   end;

   Check (Sniff_Image (ASCII.LF & "  <svg/>", "image/svg+xml") = SVG, "SVG after a newline");
   Check (Sniff_Image (Character'Val (16#EF#) & Character'Val (16#BB#) & Character'Val (16#BF#)
                       & "<svg/>", "image/svg+xml") = SVG, "SVG after a byte order mark");
   Expect (To_UTF8 (Character'Val (16#93#) & "q" & Character'Val (16#94#), "windows-1252"),
           Character'Val (16#E2#) & Character'Val (16#80#) & Character'Val (16#9C#) & "q"
           & Character'Val (16#E2#) & Character'Val (16#80#) & Character'Val (16#9D#),
           "Windows-1252 quotes");

   Expect (Host_Of ("http://user:pw@Example.COM:8080/p"), "example.com", "host without userinfo and port");
   Expect (Host_Of ("http://[::1]:80/"), "::1", "an IPv6 host");
   Check (Is_Private ("http://127.0.0.1/"), "loopback");
   Check (Is_Private ("http://10.1.2.3/"), "10/8");
   Check (Is_Private ("http://172.20.0.1/"), "172.16/12");
   Check (not Is_Private ("http://172.32.0.1/"), "outside 172.16/12");
   Check (Is_Private ("http://192.168.1.1/admin"), "192.168/16");
   Check (Is_Private ("http://169.254.169.254/latest"), "link-local");
   Check (Is_Private ("http://localhost:6379/"), "localhost");
   Check (Is_Private ("http://router.local/"), ".local");
   Check (Is_Private ("http://intranet/"), "a single-label name");
   Check (Is_Private ("http://[::1]/"), "IPv6 loopback");
   Check (Is_Private ("http://[fd00::1]/"), "IPv6 unique-local");
   Check (Is_Private ("http://[fe80::1]/"), "IPv6 link-local");
   Check (Is_Private ("http://good.example@127.0.0.1/"), "userinfo does not hide the host");
   Check (not Is_Private ("https://example.com/"), "a public name");
   Check (not Is_Private ("http://93.184.216.34/"), "a public address");
   Expect (Resolve ("https://h/", [1 .. Max_Length + 1 => 'a']), "", "an overlong URL");

   Put_Line ("Results:" & Passed'Image & " passed," & Failed'Image & " failed");
   if Failed > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Browser_Tests;
