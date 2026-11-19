--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Command_Line;
with Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;

with Adi.CSS_Imports;

with Browser_History;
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
      Check (not Size_Acceptable ("<svg" & ASCII.LF & "width='100000' height='10'>", SVG),
             "width after a newline");
      Check (not Size_Acceptable ("<svg" & ASCII.HT & "width='100000' height='10'>", SVG),
             "width after a tab");
      Check (not Size_Acceptable ("<svg width = '100000' height='10'>", SVG),
             "white space around the equals sign");
      Check (not Size_Acceptable ("<svg width='1e9' height='10'>", SVG), "an exponent");
      Check (not Size_Acceptable ("<svg width='9000in' height='1in'>", SVG), "a large unit");
      Check (not Size_Acceptable ("<svg width='10vw' height='10'>", SVG), "an unknown unit");
      Check (not Size_Acceptable ("<SVG WIDTH='100000' HEIGHT='10'>", SVG), "upper case");
      Check (not Size_Acceptable ("<svg data-width='1' width='100000' height='1'>", SVG),
             "a longer attribute name ending in width");
      Check (Size_Acceptable ("<svg stroke-width='100000' width='10' height='10'>", SVG),
             "stroke-width is not width");
      Check (Size_Acceptable ("<svg width='50%' viewBox='0 0 200 100'>", SVG),
             "a percentage falls back to the viewBox");
      Check (Image_Pixels ("<svg/>", SVG) = 300 * 150, "no size at all is 300 by 150");
      Check (Image_Pixels ("<svg width='24' height='10'>", SVG) = 240, "declared pixels");
      Check (Image_Pixels (PNG (100, 50), Raster) = 5000, "PNG pixels");
      Check (Image_Pixels ("not an image", Raster) = 0, "garbage has no pixels");
      Check (not Size_Acceptable ("<svg width='10' height='10'", SVG), "an unterminated root");
      Check (not Size_Acceptable ("<svg width='10>' height='10'><svg width='99999'>", SVG),
             "a quote holding a > ends the value, not the tag");
      Check (not Size_Acceptable ("<!-- <svg width='1' height='1'> --><svg width='99999' height='1'>", SVG),
             "a root in a comment is not the root");
      Check (not Size_Acceptable ("<svg data-x=' width=""1"" ' width='99999' height='1'>", SVG),
             "an attribute inside another's value is not read");
      Check (not Size_Acceptable ("<svg WIDTH='1' width='99999' height='1'>", SVG),
             "attribute names keep their case");
      Check (not Size_Acceptable ("<svg width='1' width='2' height='1'>", SVG), "a duplicate attribute");
      Check (not Size_Acceptable ("<!DOCTYPE svg [<!ENTITY a 'b'>]><svg width='1' height='1'>", SVG),
             "a DOCTYPE with an internal subset");
      Check (Size_Acceptable ("<!DOCTYPE svg PUBLIC 'x' 'y'><svg width='1' height='1'>", SVG),
             "a plain DOCTYPE");
      Check (not Size_Acceptable ("<svg width='8192' viewBox='0 0 1 10'>", SVG),
             "one side given keeps the viewBox's shape");
      Check (Image_Pixels ("<svg height='20' viewBox='-5 -5 10 5'>", SVG) = 40 * 20,
             "a negative origin, width from the shape");
      Check (not Size_Acceptable ("<svg viewBox='0 0 0 10'>", SVG), "an empty viewBox");
      Check (not Size_Acceptable ("<svgx width='1' height='1'>", SVG), "a root that is not svg");
      Check (Image_Pixels ("<svg width='.5' height='+3'>", SVG) = 3, "a leading point and a sign");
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
   Expect (Resolve ("https://h/", [for I in 1 .. Max_Length / 2 => (if I mod 2 = 0 then ' ' else 'a')]), "",
           "a URL overlong once percent-encoded");

   --  Forms a resolver may read as an address, failing closed.
   Check (Is_Private ("http://127.1/"), "a short dotted form");
   Check (Is_Private ("http://2130706433/"), "a decimal address");
   Check (Is_Private ("http://0x7f.1/"), "a hex part");
   Check (Is_Private ("http://0177.0.0.1/"), "an octal part");
   Check (Is_Private ("http://0x7f000001/"), "a hex address");
   Check (Is_Private ("http://localhost./"), "localhost with a trailing dot");
   Check (Is_Private ("http://router.local./"), ".local with a trailing dot");
   Check (Is_Private ("http://127.0.0.1./"), "an address with a trailing dot");
   Check (Is_Private ("http://%31%32%37.0.0.1/"), "a percent-encoded host");
   Check (Is_Private ("http:///x"), "an empty host");
   Check (Is_Private ("http://[0:0:0:0:0:0:0:1]/"), "IPv6 loopback written out");
   Check (Is_Private ("http://[::]/"), "the IPv6 unspecified address");
   Check (Is_Private ("http://[::ffff:127.0.0.1]/"), "IPv4-mapped IPv6");
   Check (Is_Private ("http://[::ffff:7f00:1]/"), "IPv4-mapped IPv6 in hex");
   Check (Is_Private ("http://[64:ff9b::7f00:1]/"), "NAT64");
   Check (Is_Private ("http://[FE80::1]/"), "IPv6 in upper case");
   Check (Is_Private ("http://[fe80::1%25eth0]/"), "an IPv6 zone");
   Check (Is_Private ("http://[1::2::3]/"), "two gaps do not parse");
   Check (Is_Private ("http://[12345::1]/"), "a long group does not parse");
   Check (Is_Private ("http://[ff02::1]/"), "IPv6 multicast");
   Check (Is_Private ("http://192.0.0.1/"), "192.0.0/24");
   Check (Is_Private ("http://198.18.0.1/"), "198.18/15");
   Check (Is_Private ("http://100.64.0.1/"), "shared address space");
   Check (Is_Private ("http://0.0.0.0/"), "0/8");
   Check (Is_Private ("http://[::127.0.0.1]/"), "IPv4-compatible IPv6");
   Check (Is_Private ("http://[::ffff:0:10.0.0.1]/"), "IPv4-translated IPv6");
   Check (Is_Private ("http://[2002:7f00:1::]/"), "6to4 of loopback");
   Check (not Is_Private ("http://[2002:808:808::]/"), "6to4 of a public address");
   Check (Is_Private ("http://localhost../"), "an empty label");
   Check (Is_Private ("http://.example.com/"), "a leading dot");
   Check (Is_Private ("http://localhost.localdomain/"), "localhost.localdomain");
   Check (Is_Private ("http://example.123/"), "a name ending in a number");
   Check (Is_Private ("http://example.0x1/"), "a name ending in a hex number");
   Check (not Is_Private ("https://cafe.de/"), "hex letters make a name");
   Check (not Is_Private ("https://bad.cafe/"), "hex letters make a name, last label too");

   --  Only a host known to be local may reach the local network.
   Check (Is_Local ("http://127.0.0.1/"), "loopback is local");
   Check (Is_Local ("http://192.168.1.1/"), "a private address is local");
   Check (Is_Local ("http://[::1]/"), "IPv6 loopback is local");
   Check (Is_Local ("http://[::ffff:10.0.0.1]/"), "a mapped private address is local");
   Check (Is_Local ("http://router.local/"), ".local is local");
   Check (Is_Local ("http://intranet/"), "a single-label name is local");
   Check (not Is_Local ("http://%31%32%37.0.0.1/"), "a percent-encoded host is not local");
   Check (not Is_Local ("http://127.1/"), "a short dotted form is not local");
   Check (not Is_Local ("http://0x7f.0.0.1/"), "a hex form is not local");
   Check (not Is_Local ("http://localhost../"), "an empty label is not local");
   Check (not Is_Local ("http://[1::2::3]/"), "an IPv6 address that does not parse is not local");
   Check (not Is_Local ("http://100.64.0.1/"), "shared space is not local");
   Check (not Is_Local ("http://224.0.0.1/"), "multicast is not local");
   Check (not Is_Local ("https://example.com/"), "a public name is not local");
   Check (not Is_Local ("https://xn--caf-dma.example/"), "an IDN is not local");

   --  A page is local by its name: one whose public name answers with a
   --  private address may not reach the local network.
   Check (not Is_Local_Page ("https://rebind.example.com/", Dialled_Private => True),
          "a public name dialled at a private address is not a local page");
   Check (Is_Local_Page ("http://192.168.1.1/", Dialled_Private => True), "a private address is");
   Check (Is_Local_Page ("http://localhost:8080/", Dialled_Private => True), "so is localhost");
   Check (Is_Local_Page ("http://[::1]/", Dialled_Private => True), "and IPv6 loopback");
   Check (Is_Local_Page ("http://intranet/", Dialled_Private => True), "a single-label name is");
   Check (not Is_Local_Page ("http://intranet/", Dialled_Private => False),
          "but not one that resolved to a public address");
   Check (not Is_Local_Page ("http://db.internal/", Dialled_Private => False),
          "nor an .internal one");
   Check (Is_Local_Page ("http://100.64.0.1/", Dialled_Private => True),
          "a private host by name dialled privately is");
   Check (not Is_Local_Page ("http://100.64.0.1/", Dialled_Private => False),
          "but not one dialled publicly");
   Check (not Is_Local_Page ("http://%65xample.com/", Dialled_Private => False),
          "nor a percent-encoded host dialled publicly");

   --  Redirects: a hop from a public name keeps what follows off the
   --  local network, whatever that name resolved to.
   declare
      Public_Origin : Boolean := False;
   begin
      Check (not Follows_Redirect ("https://rebind.example.com/", "http://192.168.1.1/",
                                   Dialled_Public => False, Allow_Private => True, Public_Origin => Public_Origin)
             and then Public_Origin,
             "a public name may not redirect into the local network");
      Public_Origin := False;
      Check (Follows_Redirect ("http://router/", "http://192.168.1.1/login",
                               Dialled_Public => False, Allow_Private => True, Public_Origin => Public_Origin)
             and then not Public_Origin,
             "a local one may");
      Check (Follows_Redirect ("http://192.168.1.1/", "https://example.com/",
                               Dialled_Public => False, Allow_Private => True, Public_Origin => Public_Origin)
             and then not Follows_Redirect ("https://example.com/", "http://10.0.0.1/",
                                            Dialled_Public => False, Allow_Private => True, Public_Origin => Public_Origin),
             "and once a hop was public, nothing after it may");
      Public_Origin := False;
      Check (not Follows_Redirect ("http://intranet/", "http://192.168.1.1/",
                                   Dialled_Public => True, Allow_Private => True,
                                   Public_Origin => Public_Origin)
             and then Public_Origin,
             "nor a local-looking name dialled at a public address");
      Public_Origin := False;
      Check (not Follows_Redirect ("http://192.168.1.1/", "http://10.0.0.1/",
                                   Dialled_Public => False, Allow_Private => False, Public_Origin => Public_Origin),
             "a request kept off the local network is redirected off it too");
      Public_Origin := False;
      Check (not Follows_Redirect ("http://intranet/", "http://192.168.1.1/",
                                   Dialled_Public => True, Allow_Private => False,
                                   Public_Origin => Public_Origin)
             and then Public_Origin,
             "nor a public hop of a request kept off the local network");
      Check (not Follows_Redirect ("https://example.com/", "ftp://example.com/",
                                   Dialled_Public => False, Allow_Private => True, Public_Origin => Public_Origin),
             "nor off http and https");
   end;
   Check (Is_Private ("http://224.0.0.1/"), "multicast");
   Check (Is_Private ("http://255.255.255.255/"), "broadcast");
   Check (Is_Private ("http://256.1.1.1/"), "an octet past 255");
   Check (Is_Private ("http://db.internal/"), ".internal");
   Check (Is_Private ("http://x.home.arpa/"), ".home.arpa");
   Check (not Is_Private ("http://[2606:2800:220:1:248:1893:25c8:1946]/"), "public IPv6");
   Check (not Is_Private ("http://8.8.8.8/"), "another public address");
   Check (not Is_Private ("https://cafe.example.com./"), "a public name with a trailing dot");
   Check (not Is_Private ("https://deadbeef.com/"), "a hex-looking public name");
   Check (not Is_Web ("http://user@/"), "userinfo without a host is not web");

   --  Addresses a resolver gives, for where a name really leads.
   Check (Is_Public_Address ("93.184.216.34"), "a public IPv4 address");
   Check (Is_Public_Address ("2606:2800:220:1:248:1893:25c8:1946"), "a public IPv6 address");
   Check (not Is_Public_Address ("127.0.0.1"), "loopback is not public");
   Check (not Is_Public_Address ("10.0.0.5"), "a private address is not public");
   Check (not Is_Public_Address ("::1"), "IPv6 loopback is not public");
   Check (not Is_Public_Address ("::ffff:192.168.0.1"), "a mapped private address is not public");
   Check (not Is_Public_Address ("fe80::1%eth0"), "a zoned address is not public");
   Check (not Is_Public_Address ("100.64.0.1"), "shared space is not public");
   Check (not Is_Public_Address ("dead.be"), "a name is not an address");
   Check (not Is_Public_Address ("127.1"), "a short form is not an address");
   Check (not Is_Public_Address ("fec0::1"), "IPv6 site-local is not public");
   Check (not Is_Public_Address ("2001:0:4136:e378:8000:63bf:3fff:fdd2"), "Teredo is not public");
   Check (not Is_Public_Address ("64:ff9b:1::a00:1"), "local-use NAT64 is not public");
   Check (not Is_Public_Address ("64:ff9b::a00:1"), "NAT64 of a private address is not public");
   Check (Is_Public_Address ("64:ff9b::808:808"), "NAT64 of a public address is public");
   Check (not Is_Public_Address ("100::1"), "the discard prefix is not public");
   Check (not Is_Public_Address ("FE80::1"), "upper case IPv6 is read");
   Check (Is_Public_Address ("2001:4860:4860::8888"), "a public 2001: address is public");
   Check (not Is_Public_Address (""), "nothing is not an address");

   Check (Downgrades ("https://a/", "http://b/"), "https to http downgrades");
   Check (Downgrades ("HTTPS://a/", "HTTP://b/"), "whatever the case");
   Check (not Downgrades ("https://a/", "https://b/"), "https to https");
   Check (not Downgrades ("http://a/", "http://b/"), "http to http");
   Check (not Downgrades ("http://a/", "https://b/"), "http to https");

   --  The history changes only as pages arrive.
   declare
      use Browser_History;
      H : History;
   begin
      Start_New (H);
      Arrived (H, "a");
      Start_New (H);
      Arrived (H, "b");
      Start_New (H);
      Arrived (H, "c");
      Check (Position (H) = 3 and then Length (H) = 3, "three pages, three entries");

      --  Two navigations before either page arrives make one entry.
      Start_New (H);
      Start_New (H);
      Arrived (H, "d");
      Check (Length (H) = 4 and then Entry_At (H, 4) = "d", "overlapping navigations add one entry");

      --  Stopped before its page arrives: nothing changes.
      Start_New (H);
      Cancel (H);
      Arrived (H, "late");
      Check (Length (H) = 4 and then Position (H) = 4, "a stopped navigation leaves no entry");

      --  Two quick Backs go two entries back.
      Start_Return (H, Browser_History.Base (H) - 1);
      Check (Browser_History.Base (H) = 3 and then Position (H) = 4, "a return in flight is where Back counts from");
      Start_Return (H, Browser_History.Base (H) - 1);
      Arrived (H, "b");
      Check (Position (H) = 2 and then Length (H) = 4, "two Backs land two entries back");
      Check (Can_Back (H) and then Can_Forward (H), "both ways open in the middle");

      --  A return that is stopped leaves the position.
      Start_Return (H, 1);
      Cancel (H);
      Check (Position (H) = 2 and then Browser_History.Base (H) = 2, "a stopped return stays put");

      --  A redirect on a return rewrites that entry.
      Start_Return (H, 3);
      Arrived (H, "c2");
      Check (Position (H) = 3 and then Entry_At (H, 3) = "c2", "the entry takes the final address");

      --  A new page from the middle drops what was ahead.
      Start_Return (H, 2);
      Arrived (H, "b");
      Start_New (H);
      Arrived (H, "e");
      Check (Length (H) = 3 and then Entry_At (H, 3) = "e" and then not Can_Forward (H),
             "a new page drops the forward entries");
   end;

   --  A page as large as Browser_Net lets one be is converted and
   --  wrapped without running out of stack.
   declare
      Size : constant := 8 * 2**20;
      Data : constant Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded."*" (Size / 4, "a<b" & Character'Val (16#E9#));
      Raised : Boolean := False;
   begin
      begin
         Check (To_UTF8 (Ada.Strings.Unbounded.To_String (Data), "utf-8")'Length > 0
                and then To_UTF8 (Ada.Strings.Unbounded.To_String (Data), "windows-1252")'Length > Size
                and then Text_Page (Ada.Strings.Unbounded.To_String (Data))'Length > Size,
                "an 8 MiB page is decoded and wrapped");
      exception
         when Storage_Error =>
            Raised := True;
      end;
      Check (not Raised, "and needs no more stack than a small one");
   end;

   --  Page-sized headers, attributes, addresses and messages are read
   --  without copying them onto the stack.
   declare
      function Run (Before, Unit : String; N : Natural; After : String) return String is
         R : Ada.Strings.Unbounded.Unbounded_String :=
           Ada.Strings.Unbounded.To_Unbounded_String (Before);
      begin
         for K in 1 .. N loop
            Ada.Strings.Unbounded.Append (R, Unit);
         end loop;
         Ada.Strings.Unbounded.Append (R, After);
         return Ada.Strings.Unbounded.To_String (R);
      end Run;

      Size : constant := 8 * 2**20;
   begin
      Check (Charset_Of (Run ("text/html; charset=", "x", Size, ""))'Length = Size,
             "an 8 MiB charset is read");
      Check (Image_Pixels (Run ("<svg ", "w", 65_000, "='1' width='2' height='3'/>"), SVG) = 6,
             "an attribute name of 65,000 characters is read past");
      Check (Message_Page ("Title", Run ("", "a", Size, ""))'Length > Size,
             "an 8 MiB message is wrapped");
      Check (Resolve ("http://a/", Run ("", "a", Size, "")) = "",
             "an 8 MiB reference resolves to nothing");
      Check (From_Input (Run ("", "a", Size, "")) = "",
             "and 8 MiB typed resolves to nothing");
      Check (Host_Of (Run ("http://u@", "h", Max_Length - 20, "./")) /= "",
             "a host as long as a URL may be is read");
   end;

   --  A sheet's import reaches the session as the view resolves it,
   --  against the reference that named the sheet; the session resolves
   --  that against the page. It must come out where the import resolved
   --  against the sheet's own address would.
   declare
      Page : constant String := "https://h/docs/lib/page.html?x#y";
      type Case_Pair is record
         Sheet, Import : Ada.Strings.Unbounded.Unbounded_String;
      end record;
      function "+" (S : String) return Ada.Strings.Unbounded.Unbounded_String
        renames Ada.Strings.Unbounded.To_Unbounded_String;
      Cases : constant array (Positive range <>) of Case_Pair :=
        [(+"_static/classic.css", +"basic.css"),
         (+"_static/classic.css", +"./basic.css"),
         (+"_static/classic.css", +"../basic.css"),
         (+"_static/classic.css", +"../../../../basic.css"),
         (+"../_static/a.css", +"b/c.css"),
         (+"../_static/a.css", +"../../up.css"),
         (+"a.css", +"/root.css"),
         (+"a.css", +"//cdn.example/x.css"),
         (+"a.css", +"https://other.example/x.css"),
         (+"/s/a.css", +"b.css?v=1#f"),
         (+"https://cdn.example/s/a.css", +"../b.css"),
         (+"//cdn.example/s/a.css", +"b.css"),
         (+"s/a.css?v=2", +"b.css"),
         (+"s/a.css", +"?v=3"),
         (+"s/t/a.css", +"../.."),
         (+"s/a.css", +"x/../c:d.css")];
   begin
      for C of Cases loop
         declare
            Sheet  : constant String := Ada.Strings.Unbounded.To_String (C.Sheet);
            Import : constant String := Ada.Strings.Unbounded.To_String (C.Import);
         begin
            Expect (Resolve (Page, Adi.CSS_Imports.Resolve (Sheet, Import)),
                    Resolve (Resolve (Page, Sheet), Import),
                    "import " & Import & " in " & Sheet);
         end;
      end loop;
   end;

   Put_Line ("Results:" & Passed'Image & " passed," & Failed'Image & " failed");
   if Failed > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Browser_Tests;
