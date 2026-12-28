--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;

with AHT.PEM;
with AHT.Root_Store;

with Adi.Core;
with Adi.CSS_Imports;
with Adi.CSS_Styles;
with Adi.Dispatch;
with Adi.OS;
with Adi.SDL;
with Adi.SDL.Events;
with Adi.SDL.TTF;
with Adi.Settings;
with Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Html_View;
with Adi.Widget.Label;
with Adi.Widget.RLottie;
with Adi.Widget.Text_Input;
with Adi.Widget_Styles;
with Adi.Window;

with GNAT.SHA256;
with GNAT.Sockets;
with Interfaces.C;

with Browser_History;
with Browser_Net;
with Browser_Pages; use Browser_Pages;
with Browser_Session;
with Browser_Trust;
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

   type Text_Access is access constant String;
   Pages_Of_Text : constant array (Positive range <>) of Text_Access :=
     [new String'("text/plain"), new String'("text/css"), new String'("text/xml"),
      new String'("application/json"), new String'("application/ld+json"),
      new String'("application/xml"), new String'("application/atom+xml"),
      new String'("application/javascript"), new String'("application/yaml"), new String'("application/x-ndjson"),
      new String'("application/toml")];
   BOM : constant String :=
     Character'Val (16#EF#) & Character'Val (16#BB#) & Character'Val (16#BF#);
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

   --  The address bar's text.
   declare
      --  UTF-8 of the code points given.
      function UTF8 (Points : Wide_Wide_String) return String is
         R : Ada.Strings.Unbounded.Unbounded_String;
      begin
         for P of Points loop
            declare
               C : constant Natural := Wide_Wide_Character'Pos (P);
            begin
               if C < 16#80# then
                  Ada.Strings.Unbounded.Append (R, Character'Val (C));
               elsif C < 16#800# then
                  Ada.Strings.Unbounded.Append (R, Character'Val (16#C0# + C / 64));
                  Ada.Strings.Unbounded.Append (R, Character'Val (16#80# + C mod 64));
               else
                  Ada.Strings.Unbounded.Append (R, Character'Val (16#E0# + C / 4096));
                  Ada.Strings.Unbounded.Append (R, Character'Val (16#80# + C / 64 mod 64));
                  Ada.Strings.Unbounded.Append (R, Character'Val (16#80# + C mod 64));
               end if;
            end;
         end loop;
         return Ada.Strings.Unbounded.To_String (R);
      end UTF8;

      procedure Expect_Input (Text : String; Kind : Input_Kind; Want : String) is
         I : constant Input := Classify (Text);
      begin
         Check (I.Kind = Kind and then Ada.Strings.Unbounded.To_String (I.Text) = Want,
                "classify """ & Text & """: got " & I.Kind'Image & " """
                & Ada.Strings.Unbounded.To_String (I.Text) & """, want " & Kind'Image
                & " """ & Want & """");
      end Expect_Input;

      Rejected : constant String := "";
   begin
      --  Addresses.
      Expect_Input ("example.com", Navigate, "https://example.com");
      Expect_Input ("  http://example.com/a#f ", Navigate, "http://example.com/a#f");
      Expect_Input ("https://example.com/a b", Navigate, "https://example.com/a%20b");
      Expect_Input ("HTTPS://example.com/", Navigate, "https://example.com/");
      Expect_Input ("EXAMPLE.COM", Navigate, "https://example.com");
      Expect_Input ("Example.Com/Path", Navigate, "https://example.com/Path");
      Expect_Input ("example.com.", Navigate, "https://example.com.");
      Expect_Input ("bbc.co.uk", Navigate, "https://bbc.co.uk");
      Expect_Input ("github.com/a/b?tab=1#x", Navigate, "https://github.com/a/b?tab=1#x");
      Expect_Input ("example.com?q", Navigate, "https://example.com?q");
      Expect_Input ("example.com:8443", Navigate, "https://example.com:8443");
      Expect_Input ("localhost", Navigate, "http://localhost");
      Expect_Input ("localhost.", Navigate, "http://localhost.");
      Expect_Input ("localhost:8080", Navigate, "http://localhost:8080");
      Expect_Input ("LOCALHOST:3000/api", Navigate, "http://localhost:3000/api");
      Expect_Input ("app.localhost", Navigate, "http://app.localhost");
      Expect_Input ("127.0.0.1", Navigate, "http://127.0.0.1");
      Expect_Input ("192.168.1.1:8443/admin", Navigate, "http://192.168.1.1:8443/admin");
      Expect_Input ("8.8.8.8", Navigate, "https://8.8.8.8");
      Expect_Input ("[::1]:8080", Navigate, "http://[::1]:8080");
      Expect_Input ("[2606:4700::1111]", Navigate, "https://[2606:4700::1111]");
      Expect_Input ("[FE80::1]/x", Navigate, "http://[fe80::1]/x");
      Expect_Input ("intranet/", Navigate, "http://intranet/");
      Expect_Input ("intranet:8080", Navigate, "http://intranet:8080");
      Expect_Input ("router.local", Navigate, "http://router.local");
      Expect_Input ("db.internal/x", Navigate, "http://db.internal/x");
      Expect_Input ("printer.home.arpa", Navigate, "http://printer.home.arpa");
      Expect_Input ("readme.md", Navigate, "https://readme.md");
      Expect_Input ("my_host.example.org", Navigate, "https://my_host.example.org");
      Expect_Input ("example.xn--p1ai", Navigate, "https://example.xn--p1ai");
      Expect_Input (UTF8 ("例え.中国"), Navigate, "https://xn--r8jz45g.xn--fiqs8s");
      Expect_Input (UTF8 ("bücher.de"), Navigate, "https://xn--bcher-kva.de");
      Expect_Input (UTF8 ("BÜCHER.DE/ä"), Navigate, "https://xn--bcher-kva.de/%C3%A4");
      Expect_Input (UTF8 ("москва.рф"), Navigate, "https://xn--80adxhks.xn--p1ai");
      Check (not Classify ("example.com").Explicit and then Classify ("https://e.com").Explicit,
             "whether the scheme was typed");

      --  Searches.
      Expect_Input ("node.js", Search, "node.js");
      Expect_Input ("file.txt", Search, "file.txt");
      Expect_Input ("index.html", Search, "index.html");
      Expect_Input ("hello", Search, "hello");
      Expect_Input ("Hello", Search, "Hello");
      Expect_Input ("what is example.com", Search, "what is example.com");
      Expect_Input ("  two  words  ", Search, "two  words");
      Expect_Input ("tab" & ASCII.HT & "separated", Search, "tab" & ASCII.HT & "separated");
      Expect_Input ("?example.com", Search, "example.com");
      Expect_Input ("? spaced query ", Search, "spaced query");
      Expect_Input ("?https://example.com", Search, "https://example.com");
      Expect_Input ("user@example.com", Search, "user@example.com");
      Expect_Input ("3.14", Search, "3.14");
      Expect_Input ("1.2.3", Search, "1.2.3");
      Expect_Input ("1+1", Search, "1+1");
      Expect_Input ("c++", Search, "c++");
      Expect_Input ("1/2", Search, "1/2");
      Expect_Input ("what?", Search, "what?");
      Expect_Input ("example..com", Search, "example..com");
      Expect_Input (".com", Search, ".com");
      Expect_Input ("example.com..", Search, "example.com..");
      Expect_Input ("example.com:99999", Search, "example.com:99999");
      Expect_Input ("example.com:", Search, "example.com:");
      Expect_Input ("foo:bar", Search, "foo:bar");
      Expect_Input ("a.b.c", Search, "a.b.c");
      Expect_Input ("[::1", Search, "[::1");
      Expect_Input ("[nothex]", Search, "[nothex]");
      Expect_Input (UTF8 ("例え.テスト"), Search, UTF8 ("例え.テスト"));
      Expect_Input (UTF8 ("café"), Search, UTF8 ("café"));

      --  Refused.
      Expect_Input ("", Refuse, Rejected);
      Expect_Input ("   ", Refuse, Rejected);
      Expect_Input ("?", Refuse, Rejected);
      Expect_Input ("?  ", Refuse, Rejected);
      Expect_Input ("http://", Refuse, Rejected);
      Expect_Input ("a" & ASCII.NUL & "b", Refuse, Rejected);
      Expect_Input ("file:///etc/passwd", Refuse, "file");
      Expect_Input ("javascript:alert(1)", Refuse, "javascript");
      Expect_Input ("JavaScript:x", Refuse, "javascript");
      Expect_Input ("data:text/html,x", Refuse, "data");
      Expect_Input ("about:blank", Refuse, "about");
      Expect_Input ("ftp://example.com/", Refuse, "ftp");
      Expect_Input ("gopher://example.com/", Refuse, "gopher");
      Expect_Input ("mailto:a@example.com", Refuse, "mailto");
      Expect_Input ("view-source:https://example.com/", Refuse, "view-source");

      --  Credentials are neither opened nor searched for.
      declare
         procedure Expect_Credentials (Text : String) is
            I : constant Input := Classify (Text);
         begin
            Check (I.Kind = Refuse and then I.Credentials, "credentials refused: " & Text);
         end Expect_Credentials;
      begin
         Expect_Credentials ("admin:secret@192.168.1.1");
         Expect_Credentials ("user:pw@host");
         Expect_Credentials ("user:pw@example.com/path");
         Expect_Credentials ("u:@example.com");
         Expect_Credentials ("admin:secret@192.168.1.1 now");
         Expect_Credentials ("user:pw@host/some path");
         Expect_Credentials ("a:b@c d");
         Check (not Classify ("example.com").Credentials
                and then not Classify ("file:///x").Credentials,
                "nothing else is credentials");
      end;
      Expect_Input ("email me at: bob@x.com", Search, "email me at: bob@x.com");
      Expect_Input ("admin:my secret@host", Search, "admin:my secret@host");
      Expect_Input ("mailto:bob@x.com", Refuse, "mailto");
      Expect_Input ("mailto:bob@x.com hi", Search, "mailto:bob@x.com hi");
      Expect_Input ("user@host:8080", Search, "user@host:8080");

      --  A known scheme without // and with white space is text.
      Expect_Input ("ssh: connection refused", Search, "ssh: connection refused");
      Expect_Input ("file: not found", Search, "file: not found");
      Expect_Input ("about: me", Search, "about: me");
      Expect_Input ("http: the protocol", Search, "http: the protocol");
      Expect_Input ("ssh://host with space", Refuse, "ssh");
      Expect_Input ("about:blank", Refuse, "about");

      --  http:host is http://host.
      Expect_Input ("http:example.com", Navigate, "http://example.com");
      Expect_Input ("HTTPS:/Example.com/x", Navigate, "https://example.com/x");
      Expect_Input ("http:", Refuse, Rejected);

      --  A typed URL's host is lower-cased and punycoded too.
      Expect_Input ("HTTPS://EXAMPLE.COM/PATH", Navigate, "https://example.com/PATH");
      Expect_Input (UTF8 ("https://пример.рф/"), Navigate, "https://xn--e1afmkfd.xn--p1ai/");
      Expect_Input (UTF8 ("https://user:pw@Пример.рф:8080/П"), Navigate,
                    "https://user:pw@xn--e1afmkfd.xn--p1ai:8080/%D0%9F");
      Expect_Input ("http://[::1]:8080/", Navigate, "http://[::1]:8080/");
      Expect_Input ("http://[FE80::1]/", Navigate, "http://[fe80::1]/");
      Expect_Input ("https://" & Character'Val (16#C3#) & ".com/", Refuse, Rejected);
      Expect_Input ("https://exa mple.com/", Refuse, Rejected);
      Expect_Input ("https://example.com" & ASCII.HT & "x/", Refuse, Rejected);
      Expect_Input ("https://%65xample.com/", Refuse, Rejected);
      Expect_Input ("https://example.com:%38%30/", Refuse, Rejected);
      Expect_Input ("http://[fe80::1%25eth0]/", Refuse, Rejected);
      Expect_Input ("https://us%40er:p w@example.com/a b", Navigate,
                    "https://us%40er:p%20w@example.com/a%20b");

      --  Digits and dots that are no canonical address are not sent away.
      Expect_Input ("010.0.0.1:80", Refuse, Rejected);
      Expect_Input ("192.168.001.001:80", Refuse, Rejected);
      Expect_Input ("192.168.001.001", Refuse, Rejected);
      Expect_Input ("1.2.3/x", Refuse, Rejected);
      Expect_Input ("3.14", Search, "3.14");
      Expect_Input ("0x7f.1/", Navigate, "http://0x7f.1/");

      --  Full stops IDNA reads as dots, and spaces beyond ASCII.
      Expect_Input (UTF8 ("例え。中国"), Navigate, "https://xn--r8jz45g.xn--fiqs8s");
      Expect_Input (UTF8 ("example．com/x"), Navigate, "https://example.com/x");
      Expect_Input (UTF8 ("example｡com"), Navigate, "https://example.com");
      Expect_Input (UTF8 ("a" & Wide_Wide_Character'Val (16#A0#) & "b.com"), Search,
                    UTF8 ("a" & Wide_Wide_Character'Val (16#A0#) & "b.com"));
      Expect_Input (UTF8 ("example.com" & Wide_Wide_Character'Val (16#3000#) & "x"), Search,
                    UTF8 ("example.com" & Wide_Wide_Character'Val (16#3000#) & "x"));

      --  Labels.
      Expect (To_ASCII_Label (UTF8 ("münchen")), "xn--mnchen-3ya", "punycode");
      Expect (To_ASCII_Label (UTF8 ("MÜNCHEN")), "xn--mnchen-3ya", "punycode of upper case");
      Expect (To_ASCII_Label (UTF8 ("他们为什么不说中文")), "xn--ihqwcrb4cv8a8dqg056pqjye",
              "RFC 3492 sample (B)");
      Expect (To_ASCII_Label (UTF8 ("ليهمابتكلموشعربي؟")), "xn--egbpdaj6bu4bxfgehfvwxn",
              "RFC 3492 sample (A)");
      Expect (To_ASCII_Label ("ABC-d"), "abc-d", "an ASCII label is lower-cased");
      Expect (To_ASCII_Label ("caf" & Character'Val (16#E9#)), "", "Latin-1 is no UTF-8");
      Expect (To_ASCII_Label (Character'Val (16#C0#) & Character'Val (16#80#)), "", "an overlong form");
      Expect (To_ASCII_Label (UTF8 ([1 .. Max_Label_Length + 1 => 'ü'])), "", "a label too long");
      Check (Is_TLD ("com") and then Is_TLD ("COM") and then Is_TLD ("aaa") and then Is_TLD ("zw"),
             "top-level domains, first and last among them");
      Check (Is_TLD ("xn--p1ai") and then Is_TLD (UTF8 ("рф")) and then Is_TLD (UTF8 ("中国")),
             "internationalized ones, either way");
      Check (not Is_TLD ("js") and then not Is_TLD ("") and then not Is_TLD ("txt")
             and then not Is_TLD ("local") and then not Is_TLD ([1 .. 30 => 'a']),
             "names that are not");

      --  Searches as URLs.
      Expect (Search_URL (Default_Search_Engine, "ada lang"),
              "https://html.duckduckgo.com/html/?q=ada+lang&kd=-1", "a search");
      Expect (Search_URL (Default_Search_Engine, "a&b=c?d#e/f%"),
              "https://html.duckduckgo.com/html/?q=a%26b%3Dc%3Fd%23e%2Ff%25&kd=-1",
              "what a query would break is encoded");
      Expect (Search_URL (Default_Search_Engine, "-._~+"),
              "https://html.duckduckgo.com/html/?q=-._~%2B&kd=-1", "unreserved characters kept");
      Expect (Search_URL (Default_Search_Engine, UTF8 ("café")),
              "https://html.duckduckgo.com/html/?q=caf%C3%A9&kd=-1", "UTF-8 bytes");
      Expect (Search_URL ("https://e.example/s?q=%s", "x"), "https://e.example/s?q=x",
              "another engine");
      Expect (Search_URL ("https://e.example/%s/%s", "x"), "https://e.example/x/%s",
              "the first %s");
      Expect (Search_URL ("https://e.example/", "x"), "", "a template without %s");
      Expect (Search_URL ("ftp://e.example/?q=%s", "x"), "", "a template that is not web");
      Expect (Search_URL (Default_Search_Engine, ""), "", "an empty query");
      Expect (Search_URL (Default_Search_Engine, [1 .. Max_Length / 3 => '/']), "",
              "a query too long once encoded");
      Check (Is_Search_Template (Default_Search_Engine)
             and then not Is_Search_Template ("%s")
             and then not Is_Search_Template ("https://e.example/"),
             "search templates");
      Expect (Search_URL ("https://e.example?q=%s", "x"), "https://e.example?q=x",
              "a query right after the host");
      Check (not Is_Search_Template ("https://%s/")
             and then not Is_Search_Template ("https://h.example%s/")
             and then not Is_Search_Template ("https://u@%s/")
             and then not Is_Search_Template ("https://h.example:%s/")
             and then not Is_Search_Template ("https://%s.example/?q=%s"),
             "the query may not choose the host");

      --  A failed page offers a search only for what was typed, when
      --  that host is the one that did not resolve.
      Check (Offers_Search ("foo.com", Name_Unknown => True, Hops => 0), "a typed name");
      Check (not Offers_Search ("foo.com", Name_Unknown => True, Hops => 1),
             "not once it redirected elsewhere");
      Check (not Offers_Search ("", Name_Unknown => True, Hops => 0), "nor for an address");
      Check (not Offers_Search ("foo.com", Name_Unknown => False, Hops => 0),
             "nor for another failure");
      Check (Is_Name_Lookup_Failure ("TCP connect to x.example: DNS lookup failed")
             and then Is_Name_Lookup_Failure
                        ("TCP connect to x.example: DNS lookup did not answer within 8.0s")
             and then not Is_Name_Lookup_Failure ("TCP connect: all candidates failed: refused"),
             "name lookup failures");
      Check (Is_Connect_Timeout ("TCP connect timed out: connect timed out [192.0.2.1: 80]")
             and then not Is_Connect_Timeout ("TCP connect: all candidates failed: refused")
             and then not Is_Connect_Timeout ("TCP read deadline expired"),
             "connect timeouts");

      --  AHT's messages, as the pinned AHT writes them. What cannot be
      --  found fails a check, saying why.
      declare
         use Ada.Directories;

         function Read (Path : String) return String is
            F    : File_Type;
            Text : Ada.Strings.Unbounded.Unbounded_String;
         begin
            Open (F, In_File, Path);
            while not End_Of_File (F) loop
               Ada.Strings.Unbounded.Append (Text, Get_Line (F) & ASCII.LF);
            end loop;
            Close (F);
            return Ada.Strings.Unbounded.To_String (Text);
         end Read;

         --  Why the pin of the crate at Crate cannot be checked, or "".
         function Check_Pin (Crate : String) return String is
            Toml_Path : constant String := Compose (Crate, "alire.toml");
         begin
            if not Exists (Toml_Path) then
               return "no " & Toml_Path;
            end if;
            declare
               Toml      : constant String := Read (Toml_Path);
               Marker    : constant String := "commit = """;
               At_Pin    : constant Natural := Ada.Strings.Fixed.Index (Toml, "aht = {");
               At_Commit : constant Natural :=
                 (if At_Pin = 0 then 0 else Ada.Strings.Fixed.Index (Toml, Marker, From => At_Pin));
            begin
               if At_Pin = 0 then
                  return "no ""aht = {"" pin in " & Toml_Path;
               elsif At_Commit = 0 or else At_Commit + Marker'Length + 7 > Toml'Last then
                  return "no AHT commit in " & Toml_Path;
               end if;
               declare
                  Commit : constant String :=
                    Toml (At_Commit + Marker'Length .. At_Commit + Marker'Length + 7);
                  TCP    : constant String :=
                    Crate & "/alire/cache/pins/aht_" & Commit & "/src/aht-transport-tcp.adb";
               begin
                  if not Exists (TCP) then
                     return "no " & TCP;
                  end if;
                  declare
                     Source : constant String := Read (TCP);
                  begin
                     if Ada.Strings.Fixed.Index (Source, """" & Name_Lookup_Marker & "failed""") = 0
                       or else Ada.Strings.Fixed.Index
                                 (Source, """" & Name_Lookup_Marker & "did not answer") = 0
                     then
                        return TCP & " no longer says a lookup failed as "
                               & "Is_Name_Lookup_Failure reads it";
                     elsif Ada.Strings.Fixed.Index
                             (Source, """" & Connect_Timeout_Marker & """") = 0
                     then
                        return TCP & " no longer says a connection timed out as "
                               & "Is_Connect_Timeout reads it";
                     end if;
                  end;
               end;
            end;
            return "";
         exception
            when E : others =>
               return "reading the pin: " & Ada.Exceptions.Exception_Message (E);
         end Check_Pin;

         Why : constant String :=
           Check_Pin (Containing_Directory
                        (Containing_Directory (Full_Name (Ada.Command_Line.Command_Name))));
      begin
         Check (Why = "", "AHT's lookup messages: " & Why);
         Check (Check_Pin ("/nonexistent/adi-browser") = "no /nonexistent/adi-browser/alire.toml",
                "a missing alire.toml is reported, not raised");
      end;
   end;
   Expect (Without_Fragment ("http://h/p#x"), "http://h/p", "without fragment");
   Expect (Fragment_Of ("http://h/p?q#x#y"), "x#y", "a fragment is all after the first #");
   Expect (Fragment_Of ("http://h/p"), "", "no fragment");
   Expect (Decoded_Fragment ("caf%C3%A9%20b"), "caf" & Character'Val (16#C3#)
           & Character'Val (16#A9#) & " b", "a fragment decodes to UTF-8");
   Expect (Decoded_Fragment ("100%"), "100%", "a malformed escape leaves a fragment as it is");
   Expect (Decoded_Fragment ("100%25%4%zz%%41"), "100%%4%zz%A", "and the escapes around it decode");
   Check (Is_Within_Page ("http://h/p", "http://h/p#x")
          and then Is_Within_Page ("http://h/p#x", "http://h/p#x")
          and then Is_Within_Page ("http://h/p#x", "http://h/p#"),
          "a link differing by its fragment stays on the page");
   Check (not Is_Within_Page ("http://h/p#x", "http://h/p")
          and then not Is_Within_Page ("http://h/p", "http://h/p?q#x")
          and then not Is_Within_Page ("", "http://h/p#x"),
          "a link without one, or to another query, is fetched");

   --  What the browser does with a refresh: one followed goes as a
   --  redirect does, and counts as one.
   declare
      Public_Origin : Boolean := False;

      function Act (From, To : String; Seconds : Natural := 0; Dialled_Public : Boolean := True;
                    Hops_Left : Natural := 5) return Refresh_Action is
      begin
         return Follows_Refresh (From, To, Seconds, Dialled_Public, Hops_Left, Public_Origin);
      end Act;
   begin
      Check (Act ("https://a.example/", "https://b.example/") = Follow and then Public_Origin,
             "a refresh at once is followed, from a public page");
      Public_Origin := False;
      Check (Act ("https://a.example/", "https://b.example/", Seconds => Refresh_Wait) = Follow,
             "so is one within Refresh_Wait");
      Check (Act ("https://a.example/", "https://b.example/", Seconds => Refresh_Wait + 1)
               = Offer_Later,
             "a later one is offered");
      Check (Act ("https://a.example/", "https://b.example/", Hops_Left => 1) = Follow,
             "the last redirect left is spent on it");
      Check (Act ("https://a.example/", "https://b.example/", Hops_Left => 0) = Offer_Spent,
             "with none left it is offered");
      Public_Origin := False;
      Check (Act ("https://a.example/", "http://u:p@127.0.0.1/") = Refuse_Private,
             "credentials do not hide a private host");
      Public_Origin := False;
      Check (Act ("https://a.example/", Resolve ("https://a.example/", "//intranet/"))
               = Refuse_Private,
             "nor does a network-path reference");
      Public_Origin := False;
      Check (Act ("https://a.example/", "http://0x7f.1/") = Refuse_Private,
             "nor a hex form of loopback");
      Check (Act ("https://a.example/", "http://b.example/") = Offer_Insecure,
             "one leaving https is offered");
      Check (Act ("http://a.example/", "https://b.example/") = Follow, "one to https is followed");
      Check (Act ("https://a.example/p", "") = Ignore, "a reload is ignored");
      Check (Act ("https://a.example/p", "https://a.example/p#top") = Ignore,
             "and so is one to the page itself");
      Check (Act ("https://a.example/", "javascript:alert(1)") = Refuse_Scheme
             and then Act ("https://a.example/", "file:///etc/passwd") = Refuse_Scheme
             and then Act ("https://a.example/", "data:text/html,x") = Refuse_Scheme,
             "only to http and https");
      Public_Origin := False;
      Check (Act ("https://a.example/", "http://192.168.1.1/") = Refuse_Private,
             "a public page may not refresh into the local network");
      Public_Origin := False;
      Check (Act ("https://a.example/", "http://localhost:8080/", Seconds => 30) = Refuse_Private,
             "not even later");
      Public_Origin := False;
      Check (Act ("http://router/", "http://192.168.1.1/login", Dialled_Public => False) = Follow
             and then not Public_Origin,
             "a local page may");
      Public_Origin := True;
      Check (Act ("http://router/", "http://192.168.1.1/login", Dialled_Public => False)
               = Refuse_Private,
             "unless a hop before it was public");
      Public_Origin := False;
      Check (Act ("http://intranet/", "http://192.168.1.1/", Dialled_Public => True)
               = Refuse_Private,
             "nor a local name dialled at a public address");
   end;

   --  A refresh followed replaces its page in the history, as a
   --  redirect does.
   declare
      use Browser_History;
      H : History;
   begin
      Start_New (H);
      Arrived (H, "https://a/");
      Start_New (H);
      Arrived (H, "https://duck/l/?uddg=x");
      Start_Return (H, Position (H));
      Arrived (H, "https://site/");
      Check (Length (H) = 2 and then Position (H) = 2 and then Entry_At (H, 2) = "https://site/"
             and then Entry_At (H, 1) = "https://a/",
             "the refresh page's entry takes its target");
   end;

   --  The browser's own pages.
   Check (Ada.Strings.Fixed.Index
            (Message_Page ("T", "D", "Search for ""x""", "https://s/?q=x&kd=-1"),
             "<a href=""https://s/?q=x&amp;kd=-1"">Search for &quot;x&quot;</a>") > 0,
          "a message page's link, escaped");
   Check (Ada.Strings.Fixed.Index (Message_Page ("T", "D"), "<a ") = 0, "and none without one");
   Expect (With_Notice ("<!doctype html><html><BODY class='a>b'><p>x</p></body></html>",
                        "Moves.", "Go", "https://n/"),
           "<!doctype html><html><BODY class='a>b'><div style='margin: 0 0 8px 0; padding: 8px 12px; "
           & "background-color: #fff8e1; border-bottom: 1px solid #e0c97a; color: #333333; "
           & "font-size: 14px'>Moves. <a href=""https://n/"">Go</a></div><p>x</p></body></html>",
           "a notice opens the body");
   Check (With_Notice ("<p>x</p>", "M", "G", "https://n/")'Length > 8
          and then With_Notice ("<p>x</p>", "M", "G", "https://n/") (1 .. 8) = "<p>x</p>",
          "and goes last without one");
   Check (Ada.Strings.Fixed.Index (With_Notice ("<bodyx><body>", "M", "G", "u"), "<body><div") > 0,
          "only a body tag opens it");
   declare
      N : constant String :=
        With_Notice ("<body>", "Moves <b>", "Continue", "https://n/""><script>x</script>");
   begin
      Check (Ada.Strings.Fixed.Index (N, "<script>") = 0
             and then Ada.Strings.Fixed.Index (N, "<b>") = 0
             and then Ada.Strings.Fixed.Index (N, "href=""https://n/&quot;&gt;&lt;script&gt;") > 0,
             "a notice escapes its text and its target");
   end;
   Expect (Refresh_Delay_Text (1), "This page moves on after a second.", "one second");
   Expect (Refresh_Delay_Text (5), "This page moves on after 5 seconds.", "seconds");
   Expect (Refresh_Delay_Text (Max_Shown_Delay), "This page moves on after 3600 seconds.",
           "the longest shown");
   Expect (Refresh_Delay_Text (Max_Shown_Delay + 1),
           "This page moves on after more than an hour.", "past it");
   Expect (Refresh_Delay_Text (Natural'Last), "This page moves on after more than an hour.",
           "the longest");

   --  An IPv6 address carries a dotted quad last only.
   Check (not Is_Public_Address ("1.2.3.4::1"), "a dotted quad before the gap does not parse");
   Check (Is_Private ("http://[1.2.3.4::1]/"), "and is not trusted");
   Check (not Is_Public_Address ("1.2.3.4:1:2:3:4:5:6"), "nor first without a gap");
   Check (Is_Public_Address ("::ffff:8.8.8.8"), "but it may come last");

   Expect (Escape ("<a href=""x"">&'</a>"),
           "&lt;a href=&quot;x&quot;&gt;&amp;&#39;&lt;/a&gt;", "escape");
   Check (Message_Page ("<b>", "<script>") /= ""
          and then (for all K in 1 .. Message_Page ("<b>", "<script>")'Length - 7 =>
                      Message_Page ("<b>", "<script>") (K .. K + 7) /= "<script>"),
          "a message page escapes what it is given");

   Expect (Media_Type_Of ("Text/HTML; charset=UTF-8"), "text/html", "media type");
   for Media of Pages_Of_Text loop
      Expect (Form_Of (Media.all, "<p>")'Image, "TEXT", Media.all);
   end loop;
   Expect (Form_Of ("text/html", "")'Image, "MARKUP", "HTML");
   Expect (Form_Of ("application/xhtml+xml", "")'Image, "MARKUP", "XHTML");
   Expect (Form_Of ("image/svg+xml", "")'Image, "PICTURE", "SVG");
   Expect (Form_Of ("application/octet-stream", "plain")'Image, "UNKNOWN", "a binary is not text");
   Expect (Form_Of ("application/pdf", "%PDF-")'Image, "UNKNOWN", "nor is a PDF");
   Expect (Form_Of ("", " " & ASCII.LF & "<!DOCTYPE HTML><p>")'Image, "MARKUP", "no type: a doctype");
   Expect (Form_Of ("", "<p>x")'Image, "MARKUP", "a tag");
   Expect (Form_Of ("", "<!-- x -->")'Image, "MARKUP", "a comment");
   Expect (Form_Of ("", "<html" & ASCII.LF & "lang=en>")'Image, "MARKUP", "a tag ended by a newline");
   Expect (Form_Of ("", "<body" & ASCII.HT & "bgcolor=red>")'Image, "MARKUP", "or a tab");
   Expect (Form_Of ("", "<html")'Image, "TEXT", "but no tag that does not end");
   Expect (Form_Of ("", "<bold>")'Image, "TEXT", "or goes on");
   Expect (Form_Of ("", Character'Val (16#89#) & "PNG....")'Image, "PICTURE", "a picture");
   Expect (Form_Of ("", "%PDF-1.7")'Image, "UNKNOWN", "a PDF");
   Expect (Form_Of ("", "<pre>")'Image, "TEXT", "nor one HTML is not told by");
   Expect (Form_Of ("", "a < b" & ASCII.HT & ASCII.ESC & "[0m")'Image, "TEXT", "text");
   Expect (Form_Of ("", "")'Image, "TEXT", "nothing at all");
   Expect (Form_Of ("", "ab" & ASCII.NUL)'Image, "UNKNOWN", "a binary byte");
   Check (Ada.Strings.Fixed.Index (Text_Page (ASCII.LF & "x"), ">" & ASCII.LF & ASCII.LF & "x<") > 0,
          "a newline that opens a text is kept");
   Check (Ada.Strings.Fixed.Index (Text_Page ("x"), "overflow-wrap: anywhere") > 0,
          "a line of text without spaces breaks");
   Expect (To_UTF8 (BOM & "caf" & Character'Val (16#C3#) & Character'Val (16#A9#), "iso-8859-1"),
           "caf" & Character'Val (16#C3#) & Character'Val (16#A9#), "a byte order mark outdoes the charset");
   Expect (To_UTF8 (BOM & BOM & "a", ""), BOM & "a", "and is taken off once");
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

      --  Each entry keeps the offset it was left at.
      Check (not Place_At (H, 3).Known, "an entry not left yet has no place");
      Leave (H, (Known => True, Offset => 30.0));
      Start_Return (H, 2);
      Check (Place_At (H, 2) = (Known => False), "nor has one on the way back to it");
      Arrived (H, "b2");
      Leave (H, (Known => True, Offset => 20.0));
      Leave (H, (Known => True, Offset => 25.0));
      Start_Return (H, 3);
      Arrived (H, "e");
      Check (Place_At (H, 2) = (Known => True, Offset => 25.0)
             and then Place_At (H, 3) = (Known => True, Offset => 30.0),
             "an entry keeps the last one, through a return to it");
      Start_Return (H, 2);
      Arrived (H, "b");
      Start_New (H);
      Arrived (H, "e");
      Check (not Place_At (H, 3).Known, "a new entry in its place starts without");

      --  Within a page an entry starts and arrives at once.
      Start_New (H);
      Arrived (H, "e#x");
      Arrived (H, "e#x");
      Check (Length (H) = 4 and then Entry_At (H, 4) = "e#x", "a place in the page is one entry");
      Start_Return (H, 3);
      Arrived (H, "e");
      Check (Position (H) = 3 and then Can_Forward (H), "back to the page without its fragment");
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
      Check (Classify (Run ("", "a", Size, "")).Kind = Refuse,
             "and 8 MiB typed is refused");
      Check (Classify (Run ("? ", "a", Size, "")).Kind = Refuse, "even as a search");
      Check (Host_Of (Run ("http://u@", "h", Max_Length - 20, "./")) /= "",
             "a host as long as a URL may be is read");
   end;

   --  Trust anchors: an override alone, else a usable system store,
   --  else the bundled roots.
   declare
      use Ada.Strings.Unbounded;
      use Browser_Trust;
      use type AHT.Root_Store.Origin_Kind;
      LF : constant Character := ASCII.LF;

      function Block (Body_Text : String) return String is
        ("-----BEGIN CERTIFICATE-----" & LF & Body_Text & LF & "-----END CERTIFICATE-----");

      Fake_Bundle : constant String :=
        "##" & LF & "## Certificate data from Mozilla as of: Thu Nov  5 04:12:01 2026 GMT" & LF
        & "##" & LF & LF & "Root One" & LF & "========" & LF & Block ("QUFB") & LF & LF
        & "Root Two" & LF & "# Fingerprint: 01:02" & LF & Block ("QkJC") & LF;
      Fake_PEM : constant String := Block ("QUFB") & LF & Block ("QkJC") & LF;

      Usable : constant AHT.Root_Store.Roots :=
        (PEM       => To_Unbounded_String (Block ("Q0ND") & LF),
         Count     => 1,
         Origin    => AHT.Root_Store.Bundle_File,
         Location  => To_Unbounded_String ("/etc/ssl/certs/ca-certificates.crt"),
         Truncated => False);
      Empty     : constant AHT.Root_Store.Roots := (others => <>);
      Truncated : constant AHT.Root_Store.Roots := (Usable with delta Truncated => True);
      From_Env  : constant AHT.Root_Store.Roots :=
        (Usable with delta Origin => AHT.Root_Store.Environment,
                           Location => To_Unbounded_String ("/tmp/my.pem"));

      Relatives : constant array (1 .. 4) of Unbounded_String :=
        [To_Unbounded_String ("certs/ca.pem"), To_Unbounded_String ("ca.pem"),
         To_Unbounded_String ("./ca.pem"), To_Unbounded_String ("~/ca.pem")];

      function Has (C : Choice; Part : String) return Boolean is
        (Ada.Strings.Fixed.Index (To_String (C.Description), Part) > 0);

      C : Choice;
   begin
      C := Decide ("", "/etc/my-ca.pem", True, False, Usable, Fake_Bundle);
      Check (C.Source = Override and then To_String (C.CA_Path) = "/etc/my-ca.pem"
             and then Length (C.CA_PEM) = 0 and then not C.Warning,
             "an override is the only source, a usable store notwithstanding");
      Expect (To_String (C.Description), "Trust: /etc/my-ca.pem", "the override described");
      C := Decide ("", "/etc/my-ca.pem", True, True, Empty, Fake_Bundle);
      Check (C.Source = Override and then Length (C.CA_PEM) = 0,
             "an override is not merged with the bundle, nor the environment's store");
      C := Decide ("", "/nonexistent/ca.pem", False, False, Usable, Fake_Bundle);
      Check (C.Source = Override and then To_String (C.CA_Path) = "/nonexistent/ca.pem"
             and then Length (C.CA_PEM) = 0 and then C.Warning
             and then Has (C, "does not exist"),
             "a missing override is still the only source, and said to be missing");
      for Relative of Relatives loop
         C := Decide ("", To_String (Relative), True, False, Usable, Fake_Bundle);
         Check (C.Source = Refused and then Length (C.CA_Path) = 0 and then Length (C.CA_PEM) = 0
                and then C.Warning and then Has (C, "not an absolute path: " & To_String (Relative)),
                "a relative override refuses: " & To_String (Relative));
      end loop;
      C := Decide ("tls.ca_path in f is not a string", "", False, False, Usable, Fake_Bundle);
      Check (C.Source = Refused and then Length (C.CA_Path) = 0 and then Length (C.CA_PEM) = 0
             and then C.Warning and then Has (C, "no secure page opens")
             and then Has (C, "tls.ca_path in f is not a string"),
             "a settings problem refuses, a usable store notwithstanding");

      C := Decide ("", "", False, False, Usable, Fake_Bundle);
      Check (C.Source = System_Store and then C.CA_PEM = Usable.PEM
             and then Length (C.CA_Path) = 0 and then not C.Warning,
             "a usable store as CA_PEM, alone");
      Expect (To_String (C.Description),
              "Trust: system store, 1 roots from /etc/ssl/certs/ca-certificates.crt",
              "the store described");
      C := Decide ("", "", False, True, From_Env, Fake_Bundle);
      Check (C.Source = System_Store and then Has (C, "SSL_CERT_FILE / SSL_CERT_DIR")
             and then Has (C, "/tmp/my.pem"),
             "a store from the environment says so");
      C := Decide ("", "", False, True, Empty, Fake_Bundle);
      Check (C.Source = Refused and then Length (C.CA_PEM) = 0 and then C.Warning
             and then Has (C, "SSL_CERT_FILE / SSL_CERT_DIR set, but no certificates found"),
             "the environment's store empty refuses, not the bundle");
      C := Decide ("", "", False, True, Truncated, Fake_Bundle);
      Check (C.Source = Refused and then Length (C.CA_PEM) = 0 and then Has (C, "cut short"),
             "the environment's store cut short refuses");

      C := Decide ("", "", False, False, Empty, Fake_Bundle);
      Check (C.Source = Bundled and then To_String (C.CA_PEM) = Fake_PEM
             and then Length (C.CA_Path) = 0 and then C.Warning,
             "no store: the bundle's certificates alone");
      Expect (To_String (C.Description),
              "Trust: bundled Mozilla roots of Thu Nov 5 04:12:01 2026 GMT, 2 roots"
              & " - no system store was found",
              "the bundle described");
      C := Decide ("", "", False, False, Truncated, Fake_Bundle);
      Check (C.Source = Bundled and then To_String (C.CA_PEM) = Fake_PEM and then C.Warning
             and then Has (C, "cut short") and then Has (C, "ca-certificates.crt"),
             "a store cut short is passed over, saying why");
      C := Decide ("", "", False, False, (Empty with delta Truncated => True), Fake_Bundle);
      Check (Has (C, "the system store was cut short") and then not Has (C, "()"),
             "a store cut short before any source names none");
      C := Decide ("", "", False, False, Empty, "");
      Check (C.Source = Bundled and then Length (C.CA_PEM) = 0 and then Has (C, "Trust: none"),
             "nothing anywhere trusts nothing");

      --  The settings file: tls.ca_path when it reads, else why not.
      declare
         Settings : Adi.Settings.Settings_Store;
         Override, Problem : Unbounded_String;

         procedure Expect_Read (Text, Want_Override, Want_Problem, What : String) is
            F : File_Type;
         begin
            Create (F, Out_File, Settings.File_Path);
            Put (F, Text);
            Close (F);
            Settings.Load;
            Read_Override (Settings, Override, Problem);
            Expect (To_String (Override) & "|" & To_String (Problem),
                    Want_Override & "|" & Want_Problem, What);
         end Expect_Read;

         No_Object : constant String := " does not read as a JSON object";
      begin
         Settings.Initialize ("test_org", "browser_tests");
         declare
            File : constant String := Settings.File_Path;
         begin
            if Ada.Directories.Exists (File) then
               Ada.Directories.Delete_File (File);
            end if;
            Settings.Load;
            Read_Override (Settings, Override, Problem);
            Expect (To_String (Override & "|" & Problem), "|", "no file");
            Expect_Read ("{""tls"": {""ca_path"": ""/etc/ca.pem""}}", "/etc/ca.pem", "",
                         "an override");
            Expect_Read ("{""tls"": {""ca_path"": ""/etc/ca.pem""}", "",
                         "the settings file " & File & No_Object, "a file that does not parse");
            Expect_Read ("", "", "the settings file " & File & No_Object, "an empty file");
            Expect_Read ("[]", "", "the settings file " & File & No_Object, "a list");
            Expect_Read ("{""tls"": {""ca_path"": """"}}", "", "", "an empty one");
            Expect_Read ("{}", "", "", "an empty object");
            Expect_Read ("{""search"": {}}", "", "", "no tls");
            Expect_Read ("{""tls"": {}}", "", "", "no tls.ca_path");
            Expect_Read ("{""tls"": ""x""}", "", "tls in " & File & " is not an object",
                         "tls of the wrong kind");
            Expect_Read ("{""tls"": null}", "", "tls in " & File & " is not an object",
                         "tls null");
            Expect_Read ("{""tls"": {""ca_path"": 3}}", "",
                         "tls.ca_path in " & File & " is not a string", "tls.ca_path a number");
            Expect_Read ("{""tls"": {""ca_path"": null}}", "",
                         "tls.ca_path in " & File & " is not a string", "tls.ca_path null");
            Ada.Directories.Delete_File (File);
         end;
      end;

      --  Only whole CERTIFICATE blocks that begin a line are taken.
      declare
         PEM   : Unbounded_String;
         Count : Natural;
      begin
         Certificates
           ("-----BEGIN TRUSTED CERTIFICATE-----" & LF & "QQ==" & LF
            & "-----END TRUSTED CERTIFICATE-----" & LF
            & "-----BEGIN CERTIFICATE-----" & LF & "open" & LF
            & Block ("QUFB") & LF
            & "x" & Block ("QkJC") & LF
            & Block ("Q0ND") & LF & "-----BEGIN CERTIFICATE-----" & LF & "tail",
            PEM, Count);
         Check (Count = 2 and then To_String (PEM) = Block ("QUFB") & LF & Block ("Q0ND") & LF,
                "trusted, unclosed, mid-line and unended blocks are left out");
         Certificates ("", PEM, Count);
         Check (Count = 0 and then Length (PEM) = 0, "no text, no certificate");
      end;
      Expect (Bundle_Date ("## Certificate data from Mozilla as of: Mon Jan  1 00:00:00 2024 GMT "
                           & ASCII.CR & LF & "x"),
              "Mon Jan 1 00:00:00 2024 GMT", "the bundle's date");
      Expect (Bundle_Date ("no date"), "", "no date line");

      --  The embedded bundle is the vendored file, and every block in
      --  it a certificate AHT accepts.
      declare
         use Ada.Streams.Stream_IO;
         use Ada.Directories;
         Root : constant String :=
           Containing_Directory (Containing_Directory (Containing_Directory
             (Containing_Directory (Full_Name (Ada.Command_Line.Command_Name)))));
         Path : constant String := Root & "/vendor/mozilla-ca/cacert.pem";
         F      : Ada.Streams.Stream_IO.File_Type;
         Vendor : Unbounded_String;
         Buffer : String (1 .. 4096);
         Last   : Natural;
         PEM    : Unbounded_String;
         Count  : Natural;
      begin
         Open (F, In_File, Path);
         while not End_Of_File (F) loop
            Last := Natural'Min (Buffer'Last, Natural (Size (F) - Index (F) + 1));
            String'Read (Stream (F), Buffer (1 .. Last));
            Append (Vendor, Buffer (1 .. Last));
         end loop;
         Close (F);
         Check (Bundled_Text = To_String (Vendor), "the embedded bundle is " & Path);
         Certificates (Bundled_Text, PEM, Count);
         Check (Count > 100, "the bundle has" & Count'Image & " certificates");
         Check (Ada.Strings.Fixed.Count (Bundled_Text, "-----BEGIN ") = Count,
                "every block in the bundle is a certificate");
         Expect (AHT.PEM.Bundle_Problem (To_String (PEM)), "", "AHT takes the bundle");
         Check (Bundle_Date (Bundled_Text) /= "", "the bundle is dated");

         --  The SHA-256 VENDORED_SOURCES.md records is the file's.
         declare
            Marker : constant String := "- SHA-256: ";
            Notes  : Ada.Text_IO.File_Type;
            Want   : Unbounded_String;
         begin
            Open (Notes, In_File, Root & "/vendor/mozilla-ca/VENDORED_SOURCES.md");
            while not End_Of_File (Notes) loop
               declare
                  Line : constant String := Get_Line (Notes);
                  At_M : constant Natural := Ada.Strings.Fixed.Index (Line, Marker);
               begin
                  if At_M > 0 then
                     Want := To_Unbounded_String (Line (At_M + Marker'Length .. Line'Last));
                  end if;
               end;
            end loop;
            Close (Notes);
            Expect (GNAT.SHA256.Digest (Bundled_Text), To_String (Want),
                    "the bundle's SHA-256 as recorded");
         end;
      exception
         when E : others =>
            Check (False, "reading " & Path & ": " & Ada.Exceptions.Exception_Message (E));
      end;

      --  As the browser starts: always some anchors, never two kinds.
      C := Choose ("");
      Check (Length (C.CA_Path) = 0
             and then (if C.Source = Refused
                       then Length (C.CA_PEM) = 0 and then Has (C, "SSL_CERT_FILE")
                       else C.Source in System_Store | Bundled
                            and then Length (C.CA_PEM) > 0
                            and then AHT.PEM.Bundle_Problem (To_String (C.CA_PEM)) = ""),
             "started without an override: " & To_String (C.Description));
      C := Choose ("/nonexistent/adi-browser/ca.pem");
      Check (C.Source = Override and then C.Warning and then Length (C.CA_PEM) = 0,
             "started with a missing override: " & To_String (C.Description));
      C := Choose ("", Problem => "p");
      Check (C.Source = Refused and then Length (C.CA_PEM) = 0, "started with a settings problem");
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

   --  The failure page, and a page the view cannot display: the session
   --  shows the failure page in its place, says so on the status line,
   --  keeps the address bar, and shows the next page.
   Check (Ada.Strings.Fixed.Index (Failure_Page, Failure_Title) > 0,
          "the failure page says the page could not be displayed");
   declare
      View    : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Address : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
      Status  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle;
      Spinner : constant Adi.Widget.RLottie.RLottie_Handle := Adi.Widget.RLottie.Create_Handle;

      --  Lays a document past a small stack out in View.
      task type Lay_Out with Storage_Size => 64 * 1024 is
         entry Done (Escaped : out Boolean);
      end Lay_Out;

      task body Lay_Out is
         use Ada.Strings.Unbounded;
         Page : Unbounded_String;
         Raised : Boolean := False;
      begin
         Append (Page, Adi.Widget.Html_View.Max_Depth * "<table><tr><td>");
         Append (Page, "deepest");
         begin
            Adi.Widget.Html_View.Set_HTML (View, To_String (Page));
            Adi.Widget.Build_Items (Adi.Widget.Html_View."+" (View));
         exception
            when others =>
               Raised := True;
         end;
         accept Done (Escaped : out Boolean) do
            Escaped := Raised;
         end Done;
      end Lay_Out;

      Escaped : Boolean := True;
      use type Adi.Widget.Html_View.Failure_Stage;
      use type Adi.Widget.Html_View.Failure_Policy;
   begin
      Adi.Widget.Set_Geometry
        (Adi.Widget.Html_View."+" (View), (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));
      Browser_Session.Attach
        (View    => View,
         Address => Address,
         Status  => Status,
         Back    => Adi.Widget.Button.Create_Handle,
         Forward => Adi.Widget.Button.Create_Handle,
         Reload  => Adi.Widget.Button.Create_Handle,
         Spinner => Spinner,
         Find_Bar    => Adi.Widget.Null_Handle,
         Find_Field  => Adi.Widget.Text_Input.Create_Handle,
         Find_Result => Adi.Widget.Label.Create_Handle,
         Default_CSS => "");
      Browser_Session.Show_Start;
      Adi.Widget.Text_Input.Set_Text (Address, "https://broken.example/");
      declare
         T : Lay_Out;
      begin
         T.Done (Escaped);
      end;
      Check (not Escaped, "a page past the stack does not escape the view");
      --  The session's Failure handler runs from Adi.Dispatch.
      Adi.Dispatch.Drain;
      Check (Adi.Widget.Html_View.Last_Failure (View).Stage = Adi.Widget.Html_View.Laying_Out,
             "the view reports it failed laying out");
      Expect (Adi.Widget.Html_View.Get_HTML (View), Failure_Page, "the failure page shows");
      Check (Adi.Widget.Html_View.Get_Failure_Policy (View) = Adi.Widget.Html_View.Contain,
             "the session contains failures");
      Expect (Adi.Widget.Text_Input.Get_Text (Address), "https://broken.example/",
              "the address bar keeps the page's address");
      Browser_Session.Show_Start;
      Adi.Widget.Build_Items (Adi.Widget.Html_View."+" (View));
      Check (Ada.Strings.Fixed.Index (Adi.Widget.Html_View.Get_HTML (View), "Adi Browser") > 0
             and then Adi.Widget.Html_View.Last_Failure (View).Stage
                        = Adi.Widget.Html_View.No_Failure
             and then Adi.Widget.Item_Count (Adi.Widget.Html_View."+" (View)) > 1,
             "the next page shows");
   end;

   --  Before Set_Trust there are no anchors: an https fetch fails as
   --  AHT refuses it, before anything is dialled.
   declare
      procedure Notified is null;
      R     : Browser_Net.Result;
      Found : Boolean := False;
   begin
      Browser_Net.Start (Notified'Unrestricted_Access);
      Browser_Net.Request (Browser_Net.Page, "https://127.0.0.1:1/", Generation => 1,
                           Allow_Private => True);
      for Tries in 1 .. 500 loop
         Found := Browser_Net.Take (R);
         exit when Found;
         delay 0.01;
      end loop;
      Check (Found and then not R.OK
             and then Ada.Strings.Fixed.Index
                        (Ada.Strings.Unbounded.To_String (R.Error), "no trust anchors") > 0,
             "https before Set_Trust: " & Ada.Strings.Unbounded.To_String (R.Error));
   end;

   --  A navigation under way: the page shown still lays out, and an
   --  image it has not asked for is on its way, not failed; once
   --  stopped, it will not come. After the requests above, as it moves
   --  the generation on past theirs.
   declare
      use type Adi.Widget.Item_Kind;
      View : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;

      function Shows_Alt return Boolean is
      begin
         for I in 1 .. Adi.Widget.Item_Count (Adi.Widget.Html_View."+" (View)) loop
            declare
               It : constant Adi.Widget.Item :=
                 Adi.Widget.Get_Item (Adi.Widget.Html_View."+" (View), I);
            begin
               if It.Kind = Adi.Widget.Text_Item
                 and then Ada.Strings.Fixed.Index
                            (Ada.Strings.Unbounded.To_String (It.Text_Content), "Alt") > 0
               then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end Shows_Alt;
   begin
      Adi.Widget.Set_Geometry
        (Adi.Widget.Html_View."+" (View), (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));
      Browser_Session.Attach
        (View    => View,
         Address => Adi.Widget.Text_Input.Create_Handle,
         Status  => Adi.Widget.Label.Create_Handle,
         Back    => Adi.Widget.Button.Create_Handle,
         Forward => Adi.Widget.Button.Create_Handle,
         Reload  => Adi.Widget.Button.Create_Handle,
         Spinner => Adi.Widget.RLottie.Create_Handle,
         Find_Bar    => Adi.Widget.Null_Handle,
         Find_Field  => Adi.Widget.Text_Input.Create_Handle,
         Find_Result => Adi.Widget.Label.Create_Handle,
         Default_CSS => "");
      Adi.Widget.Html_View.Set_HTML
        (View, "<p><img src='https://img.example/a.png' width='100' height='40'"
               & " alt='Alt words'></p>");
      --  Fails before anything is dialled: no trust anchors.
      Browser_Session.Go_To ("https://127.0.0.1:1/");
      Adi.Widget.Build_Items (Adi.Widget.Html_View."+" (View));
      Check (not Shows_Alt, "while a navigation is under way, an image is on its way");
      --  Stop lays the page out again itself.
      Browser_Session.Stop;
      Adi.Widget.Build_Items (Adi.Widget.Html_View."+" (View));
      Check (Shows_Alt, "stopped, it will not come: its alt text shows");
   end;
   --  The page's context menu, in a window whose root scrolls the view: a
   --  right click opens it and neither follows a link nor clears the
   --  selection; a click elsewhere closes it.
   declare
      use Adi.CSS_Styles;
      use Adi.Widget;
      use type Adi.Core.Pixel_Type;
      use type Adi.SDL.SDL_InitFlags;

      View    : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      View_W  : constant Widget_Handle := Adi.Widget.Html_View."+" (View);
      Root    : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Address : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
      Status  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle;
      Bar     : constant Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
      Field   : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
      Result  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle;
      Win     : Adi.Window.Window_Handle;

      procedure Press
        (Key : Adi.SDL.Events.SDL_Scancode; Mods : Adi.SDL.Events.SDL_Keymod := 0;
         Code : Adi.SDL.Events.SDL_Keycode := 0) is
      begin
         Adi.Window.On_Key_Down (Win, Key, Code, Mods, Repeat => False);
         Adi.Window.On_Key_Up (Win, Key, Mods, Repeat => False);
         Adi.Window.Render (Win);
      end Press;

      procedure Click (X, Y : Adi.Core.Pixel_Type; Button : Adi.Core.Mouse_Button) is
      begin
         Adi.Window.On_Mouse_Down (Win, X, Y, Button);
         Adi.Window.On_Mouse_Up (Win, X, Y, Button);
         Adi.Window.Render (Win);
      end Click;

      function Popup return Widget_Handle is
        (Adi.Window.Get_Overlay_Handle (Win, Adi.Window.Overlay_Count (Win)));

      function Row_Text (I : Positive) return String is
        (Adi.Widget.Label.Get_Text
           (Adi.Widget.Label.Try_As_Label (Get_Child_Handle (Popup, I))));

      --  The open menu's entries, each followed by a comma, a disabled
      --  one in parentheses; "" when none is open.
      function Menu return String is
         use Ada.Strings.Unbounded;
         Result : Unbounded_String;
      begin
         if Adi.Window.Overlay_Count (Win) > 0 then
            for I in 1 .. Child_Count (Popup) loop
               Append (Result,
                       (if Is_Disabled (Get_Child_Handle (Popup, I))
                        then "(" & Row_Text (I) & ")" else Row_Text (I)) & ",");
            end loop;
         end if;
         return To_String (Result);
      end Menu;

      --  Presses the open menu's entry Text; none is a failed check.
      procedure Choose (Text : String) is
      begin
         if Adi.Window.Overlay_Count (Win) > 0 then
            for I in 1 .. Child_Count (Popup) when Row_Text (I) = Text loop
               declare
                  G : constant Adi.Core.Rectangle :=
                    Adi.Window.Geometry_In_Window (Get_Child_Handle (Popup, I));
               begin
                  Click (G.X + G.Width / 2.0, G.Y + G.Height / 2.0, Adi.Core.Left_Button);
                  return;
               end;
            end loop;
         end if;
         Check (False, "the menu offers " & Text);
      end Choose;

      procedure Show (Href : String) is
      begin
         Adi.Widget.Html_View.Set_HTML
           (View, "<style>a { display: block; height: 100px }</style><a href='" & Href
                  & "'>alpha</a><div style='height: 900px'></div><a href='far.html'></a>");
         Adi.Window.Render (Win);
      end Show;

      --  Waits for the page asked for, which fails: there is no trust
      --  anchor.
      procedure Arrive is
      begin
         for Tries in 1 .. 500 loop
            Adi.Dispatch.Drain;
            exit when Ada.Strings.Fixed.Index
                        (Adi.Widget.Html_View.Get_HTML (View), "cannot be opened") > 0;
            delay 0.01;
         end loop;
      end Arrive;

      function Shown_Address return String is (Adi.Widget.Text_Input.Get_Text (Address));

      Right : Adi.Core.Mouse_Button renames Adi.Core.Right_Button;
      Left  : Adi.Core.Mouse_Button renames Adi.Core.Left_Button;
      Plain : constant String := "(Back),(Forward),(Reload),Select all,";
      Links : constant String := "Open link,Copy link address,";

      Page_1 : constant String := "https://127.0.0.1:1/dir/page";
      Page_2 : constant String := "https://127.0.0.1:1/dir/two.html?x=1";
   begin
      Ada.Environment_Variables.Set ("SDL_VIDEO_DRIVER", "dummy");
      Check (Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO or Adi.SDL.SDL_INIT_EVENTS))
             and then Boolean (Adi.SDL.TTF.TTF_Init), "SDL starts");
      Win := Adi.Window.Create_Window_Handle ("Menu", (800.0, 600.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (Win, False);
      Set_Part_Style
        (Root, Main_Part,
         Adi.Widget_Styles.From
           (Style_Rules'(Overflow_Y => Set (Overflow_Auto), others => <>)).Build);
      Set_Part_Style
        (View_W, Main_Part,
         Adi.Widget_Styles.From
           (Style_Rules'(Height => Set (Size (Px (2000.0))), others => <>)).Build);
      Add_Child (Root, View_W);
      Add_Child (Bar, Adi.Widget.Text_Input."+" (Field));
      Add_Child (Root, Bar);
      Adi.Widget.Text_Input.Connect_Changed (Field, Browser_Session.On_Find_Changed'Access);
      Adi.Window.Connect_Key_Down (Win, Browser_Session.On_Key'Access);
      Adi.Window.Set_Root (Win, Root);
      Browser_Session.Attach
        (View    => View,
         Address => Address,
         Status  => Status,
         Back    => Adi.Widget.Button.Create_Handle,
         Forward => Adi.Widget.Button.Create_Handle,
         Reload  => Adi.Widget.Button.Create_Handle,
         Spinner => Adi.Widget.RLottie.Create_Handle,
         Find_Bar    => Bar,
         Find_Field  => Field,
         Find_Result => Result,
         Default_CSS => "");
      Show (Page_1);

      Click (50.0, 300.0, Right);
      Expect (Menu, Plain, "the menu beside a link, nothing selected");
      Choose ("Back");
      Expect (Menu, Plain, "a disabled entry does nothing");
      Click (700.0, 500.0, Left);
      Check (Adi.Window.Overlay_Count (Win) = 0, "a click elsewhere closes the menu");

      Click (50.0, 50.0, Right);
      Expect (Menu, Links & Plain, "the menu on a link");
      Expect (Shown_Address, "", "a right click follows no link");
      Expect (Adi.Widget.Html_View.Selected_Text (View), "", "nor selects");

      Choose ("Select all");
      Expect (Adi.Widget.Html_View.Selected_Text (View), "alpha", "Select all");
      Check (Adi.Window.Get_Focus_Handle (Win) = View_W, "and the page has the focus");
      Click (50.0, 300.0, Right);
      Expect (Menu, "Copy," & Plain, "the menu with a selection");
      Expect (Adi.Widget.Html_View.Selected_Text (View), "alpha",
              "a right click keeps the selection");
      Choose ("Copy");
      Expect (Adi.OS.Get_Clipboard_Text, "alpha", "Copy");

      --  On its way, Stop. The result waits in Adi.Dispatch, not drained
      --  here.
      Click (50.0, 50.0, Left);
      Expect (Shown_Address, Page_1, "a left click follows the link");
      Click (50.0, 300.0, Right);
      Expect (Menu, "(Back),(Forward),Stop,Select all,", "the menu while loading");
      Choose ("Stop");
      Click (50.0, 300.0, Right);
      Expect (Menu, Plain, "stopped, Reload is back");
      Click (700.0, 500.0, Left);

      --  The page there fails, and is the one its links are read from.
      Browser_Session.Go_To (Page_1);
      Arrive;
      Show ("two.html?x=1");
      Click (50.0, 50.0, Right);
      Choose ("Copy link address");
      Expect (Adi.OS.Get_Clipboard_Text, Page_2,
              "Copy link address");
      Set_Scroll_Offset_Y (Root, 1000.0);
      Adi.Window.Render (Win);
      Click (50.0, 50.0, Right);
      Choose ("Copy link address");
      Expect (Adi.OS.Get_Clipboard_Text, "https://127.0.0.1:1/dir/far.html",
              "of a link in a view its parent scrolled");
      Set_Scroll_Offset_Y (Root, 0.0);

      Show ("mailto:a@b.example");
      Click (50.0, 50.0, Right);
      Choose ("Open link");
      Check (Ada.Strings.Fixed.Index
               (Adi.Widget.Label.Get_Text (Status), "Blocked a link to mailto") > 0
             and then Shown_Address = Page_1,
             "Open link refuses what a click does");
      Show ("two.html?x=1");
      Click (50.0, 50.0, Right);
      Choose ("Open link");
      Expect (Shown_Address, Page_2, "Open link");
      Arrive;

      Show ("two.html?x=1");
      Click (50.0, 300.0, Right);
      Expect (Menu, "Back,(Forward),Reload,Select all,", "the menu on a second page");
      Choose ("Back");
      Expect (Shown_Address, Page_1, "Back");
      Arrive;
      Show ("two.html?x=1");
      Click (50.0, 300.0, Right);
      Expect (Menu, "(Back),Forward,Reload,Select all,", "the menu back on the first");
      Choose ("Forward");
      Expect (Shown_Address, Page_2, "Forward");
      Arrive;
      Show ("two.html?x=1");
      Click (50.0, 300.0, Right);
      Choose ("Reload");
      Expect (Shown_Address, Page_2, "Reload stays");
      Click (50.0, 300.0, Right);
      Expect (Menu, "Back,(Forward),Stop,Select all,", "and loads");
      Click (700.0, 500.0, Left);
      Arrive;

      --  Another page arrives under the open menu, whose entries still
      --  mean what they were offered for.
      Show ("two.html?x=1");
      Click (50.0, 50.0, Right);
      Browser_Session.Go_To ("https://127.0.0.1:1/other/page");
      Arrive;
      Choose ("Copy link address");
      Expect (Adi.OS.Get_Clipboard_Text, Page_2, "the link the menu opened on");
      Show ("two.html?x=1");
      Adi.Widget.Html_View.Select_All (View);
      Click (50.0, 50.0, Right);
      Show ("three.html");
      Expect (Adi.Widget.Html_View.Selected_Text (View), "", "a new document selects nothing");
      Choose ("Copy");
      Expect (Adi.OS.Get_Clipboard_Text, "alpha", "the text selected when the menu opened");

      --  Find in page.
      declare
         use Adi.SDL.Events;
         F_Key : constant SDL_Scancode := 9;

         procedure Find_By (Key : SDL_Scancode; Mods : SDL_Keymod; Want, What : String) is
         begin
            Press (Key, Mods);
            Expect (Adi.Widget.Html_View.Selected_Text (View), Want, What);
         end Find_By;
      begin
         Adi.Widget.Html_View.Set_HTML (View, "<p>one One ONE</p>");
         Adi.Window.Render (Win);
         Check (not Is_Visible (Bar), "the find bar is closed at first");
         Press (F_Key, SDL_KMOD_CTRL, Character'Pos ('f'));
         Check (Is_Visible (Bar)
                and then Adi.Window.Get_Focus_Handle (Win) = Adi.Widget.Text_Input."+" (Field),
                "Ctrl+F opens it, its field with the keyboard");
         Adi.Window.On_Text_Input (Win, "o");
         Adi.Window.On_Text_Input (Win, "ne");
         Expect (Adi.Widget.Html_View.Selected_Text (View), "one", "typing finds");
         Find_By (SDL_SCANCODE_RETURN, 0, "One", "Enter finds the next");
         Find_By (SDL_SCANCODE_RETURN, SDL_KMOD_SHIFT, "one", "Shift+Enter the previous");
         Expect (Adi.Widget.Label.Get_Text (Result), "", "nothing to say");
         Adi.Window.On_Text_Input (Win, "x");
         Expect (Adi.Widget.Label.Get_Text (Result), "No matches", "told when nothing matches");
         Find_By (SDL_SCANCODE_BACKSPACE, 0, "one", "until something does");
         Expect (Adi.Widget.Label.Get_Text (Result), "", "told no more");
         Press (SDL_SCANCODE_ESCAPE);
         Check (not Is_Visible (Bar) and then Adi.Window.Get_Focus_Handle (Win) = View_W,
                "Escape closes the bar and the page has the keyboard");
         Press (F_Key, SDL_KMOD_CTRL, Character'Pos ('f'));
         Adi.Window.On_Text_Input (Win, "on");
         Expect (Adi.Widget.Text_Input.Get_Text (Field), "on", "opened again, it is typed over");
      end;
   end;

   --  Places within a page, served here a request at a time. A link to
   --  one while another page loads: the page shown asks again for the
   --  stylesheet the navigation cancelled.
   declare
      use GNAT.Sockets;
      use Ada.Strings.Unbounded;
      CRLF    : constant String := ASCII.CR & ASCII.LF;
      View    : constant Adi.Widget.Html_View.Html_View_Handle :=
        Adi.Widget.Html_View.Create_Handle;
      Address : constant Adi.Widget.Text_Input.Text_Input_Handle :=
        Adi.Widget.Text_Input.Create_Handle;
      Status  : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle;
      Server, Peer : Socket_Type := No_Socket;

      --  As the window does between events.
      procedure Frame is
      begin
         Adi.Dispatch.Drain;
         Adi.Widget.Build_Items (Adi.Widget.Html_View."+" (View));
         Browser_Session.Tick (Adi.Window.Null_Window_Handle);
      end Frame;

      Request : Unbounded_String;  --  The last one's head.

      --  AHT's resolver replaced by one answering after Sleep_Ms, with
      --  127.0.0.1 or, for no Addresses, that it found none; and how
      --  many times it was asked.
      procedure Fake_Lookups (Sleep_Ms, Addresses : Interfaces.C.int)
        with Import, Convention => C, External_Name => "aht_dns_install_fake_for_test";
      function Lookups return Interfaces.C.int
        with Import, Convention => C, External_Name => "aht_dns_fake_completions_for_test";
      procedure Restore_Lookups
        with Import, Convention => C, External_Name => "aht_dns_restore_real_for_test";

      --  The path of the next request, left waiting; "" if none comes.
      function Asked (Within : Positive := 500) return String is
         From   : Sock_Addr_Type;
         Result : Selector_Status;
         Head   : Ada.Streams.Stream_Element_Array (1 .. 2_000);
         Last   : Ada.Streams.Stream_Element_Offset;
         Line   : Unbounded_String;
      begin
         Request := Null_Unbounded_String;
         for Tries in 1 .. Within loop
            Frame;
            Accept_Socket (Server, Peer, From, 0.01, Status => Result);
            if Result = Completed then
               Receive_Socket (Peer, Head, Last);
               for B of Head (1 .. Last) loop
                  Append (Request, Character'Val (B));
               end loop;
               Line := Unbounded_Slice (Request, 5, Index (Request, " HTTP/") - 1);
               return To_String (Line);
            end if;
         end loop;
         return "";
      end Asked;

      procedure Answer
        (Media, Content : String; Status : String := "200 OK"; Header : String := "") is
         Channel : constant Stream_Access := Stream (Peer);
      begin
         String'Write
           (Channel, "HTTP/1.1 " & Status & CRLF & Header & "Content-Type: " & Media & CRLF
            & "Connection: close" & CRLF & "Content-Length:" & Content'Length'Image
            & CRLF & CRLF & Content);
         Close_Socket (Peer);
      end Answer;

      --  Until the status line starts with Text.
      procedure Wait_For (Text : String) is
      begin
         for Tries in 1 .. 500 loop
            Frame;
            exit when Ada.Strings.Fixed.Index (Adi.Widget.Label.Get_Text (Status), Text) = 1;
            delay 0.01;
         end loop;
      end Wait_For;

      procedure Wait_Done is
      begin
         Wait_For ("Done.");
      end Wait_Done;

      procedure Set_Height (Height : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Geometry
           (Adi.Widget.Html_View."+" (View),
            (X => 0.0, Y => 0.0, Width => 800.0, Height => Height));
      end Set_Height;

      procedure Reader_Scrolls (To : Adi.Core.Pixel_Type) is
      begin
         Adi.Widget.Set_Scroll_Offset_Y (Adi.Widget.Html_View."+" (View), To);
      end Reader_Scrolls;

      --  A frame, then the address shown, past the server's, and the
      --  scroll offset.
      function Shown return String is
         Text : constant String := Adi.Widget.Text_Input.Get_Text (Address);
      begin
         Frame;
         return Text (Ada.Strings.Fixed.Index (Text, "/p") .. Text'Last)
           & Natural (Adi.Widget.Get_Scroll_Offset_Y (Adi.Widget.Html_View."+" (View)))'Image;
      end Shown;

      Local : Sock_Addr_Type := (Family_Inet, Loopback_Inet_Addr, Any_Port);
   begin
      Create_Socket (Server);
      Bind_Socket (Server, Local);
      Listen_Socket (Server);
      Local := Get_Socket_Name (Server);
      Adi.Widget.Set_Part_Style
        (Adi.Widget.Html_View."+" (View), Adi.Widget.Main_Part,
         Adi.Widget_Styles.From
           (Adi.CSS_Styles.Style_Rules'
              (Overflow_Y => Adi.CSS_Styles.Set (Adi.CSS_Styles.Overflow_Auto), others => <>)).Build);
      Adi.Widget.Set_Geometry
        (Adi.Widget.Html_View."+" (View), (X => 0.0, Y => 0.0, Width => 800.0, Height => 600.0));
      Browser_Session.Attach
        (View    => View,
         Address => Address,
         Status  => Status,
         Back    => Adi.Widget.Button.Create_Handle,
         Forward => Adi.Widget.Button.Create_Handle,
         Reload  => Adi.Widget.Button.Create_Handle,
         Spinner => Adi.Widget.RLottie.Create_Handle,
         Find_Bar    => Adi.Widget.Null_Handle,
         Find_Field  => Adi.Widget.Text_Input.Create_Handle,
         Find_Result => Adi.Widget.Label.Create_Handle,
         Default_CSS => "");
      declare
         --  Tall by itself, by its stylesheet, and by its picture.
         Tall    : constant String :=
           "<link rel=stylesheet href=s.css><style>body { margin: 0 } div { height: 1000px }</style>"
           & "<div></div><div id=a></div><div id=b></div>";
         Styled  : constant String := "<link rel=stylesheet href=s.css><div></div>";
         Block   : constant String :=
           "<style>body { margin: 0 } div { height: 1000px } img { display: block }</style><div></div>";
         Picture : constant String := "<svg xmlns='http://www.w3.org/2000/svg' width='9' height='2000'/>";

         Port : constant String := Local.Port'Image;
         Base : constant String := "http://127.0.0.1:" & Port (Port'First + 1 .. Port'Last);
      begin
         Browser_Session.Go_To (Base & "/p#a");
         Expect (Asked, "/p", "the page is asked for");
         Answer ("text/html", Tall);
         Expect (Asked, "/s.css", "and its stylesheet");
         Expect (Shown, "/p#a 1000", "a page opens at its fragment");
         Close_Socket (Peer);
         Browser_Session.Go_To (Base & "/slow");
         Expect (Asked, "/slow", "another page is asked for");
         Close_Socket (Peer);
         Browser_Session.Go_To (Base & "/p#b");
         Expect (Asked, "/s.css", "a link within the page asks for its stylesheet again");
         Answer ("text/css", "#b { margin-top: 50px }");
         Wait_Done;
         Expect (Shown, "/p#b 2050", "and stays there as it arrives");
         Browser_Session.Back;
         Expect (Shown, "/p#a 1000", "Back goes within the page");
         Browser_Session.Forward;
         Expect (Shown, "/p#b 2050", "and Forward");
         Expect (Asked (Within => 20), "", "and neither fetches");

         --  Back, Forward and Reload go to where the entry was left.
         Reader_Scrolls (1700.0);
         Browser_Session.Back;
         Frame;  --  At #a before the reader scrolls on from it.
         Reader_Scrolls (1234.0);
         Browser_Session.Forward;
         Expect (Shown, "/p#b 1700", "Forward to where the reader was, within the page");
         Browser_Session.Back;
         Expect (Shown, "/p#a 1234", "and Back, not to the fragment");
         Browser_Session.Reload;
         Expect (Asked, "/p", "Reload fetches");
         Answer ("text/html", Tall);
         Expect (Asked, "/s.css", "its stylesheet too");
         Expect (Shown, "/p#a 1234", "and keeps the place");
         Reader_Scrolls (700.0);
         Answer ("text/css", "p { color: red }");
         Wait_Done;
         Expect (Shown, "/p#a 700", "the last stylesheet leaves the reader in place");

         Browser_Session.Go_To (Base & "/pstyled");
         Expect (Asked, "/pstyled", "a page its stylesheet makes tall");
         Answer ("text/html", Styled);
         Expect (Asked, "/s.css", "asks for it");
         Answer ("text/css", "div { height: 3000px }");
         Wait_Done;
         Expect (Shown, "/pstyled 0", "a new page starts at its top");
         Reader_Scrolls (1500.0);
         Browser_Session.Back;
         Expect (Asked, "/p", "Back to another page fetches it");
         Reader_Scrolls (1600.0);
         Answer ("text/html", Tall);
         Expect (Asked, "/s.css", "and its stylesheet");
         Answer ("text/css", "");
         Wait_Done;
         Expect (Shown, "/p#a 700", "and goes to where the reader was");
         Browser_Session.Forward;
         Expect (Asked, "/pstyled", "as Forward does");
         Answer ("text/html", Styled);
         Expect (Asked, "/s.css", "a page still short");
         Expect (Shown, "/pstyled 0", "waits");
         Answer ("text/css", "div { height: 3000px }");
         Wait_Done;
         Expect (Shown, "/pstyled 1600", "until it is tall enough, left while the next one loaded");

         Browser_Session.Go_To (Base & "/ppic");
         Expect (Asked, "/ppic", "a page its picture makes tall");
         Answer ("text/html", Block & "<img src=i.svg>");
         for Scrolled in Boolean loop
            Expect (Asked, "/i.svg", "asks for it");
            if Scrolled then
               Reader_Scrolls (100.0);
            end if;
            Answer ("image/svg+xml", Picture);
            Wait_Done;
            Expect (Shown, (if Scrolled then "/ppic 100" else "/ppic 0"),
                    "a reader who scrolls first is left there");
            Reader_Scrolls (1500.0);
            Browser_Session.Reload;
            Expect (Asked, "/ppic", "reloaded");
            Answer ("text/html", Block & "<img src=i.svg>");
         end loop;
         Expect (Asked, "/i.svg", "once more");
         Check (Shown /= "/ppic 1500", "as near as it reaches");
         Answer ("image/svg+xml", Picture);
         Wait_Done;
         Expect (Shown, "/ppic 1500", "then all the way");
         Browser_Session.Reload;
         Expect (Asked, "/ppic", "a page now shorter");
         Answer ("text/html", Block);
         Wait_Done;
         Expect (Shown, "/ppic 400", "ends at its end");

         --  A page that fails starts at its top and leaves its entry as
         --  it was. The view is low enough for the message to scroll.
         Browser_Session.Reload;
         Expect (Asked, "/ppic", "tall again");
         Answer ("text/html", Block & "<img src=i.svg>");
         Expect (Asked, "/i.svg", "with its picture");
         Answer ("image/svg+xml", Picture);
         Wait_Done;
         Reader_Scrolls (1500.0);
         Browser_Session.Reload;
         Expect (Asked, "/ppic", "a page that fails");
         Set_Height (40.0);
         Answer ("text/html", "", "302 Found", "Location: ftp://h/" & CRLF);
         Wait_For ("Failed");
         Expect (Shown, "/ppic 0", "is shown from its top");
         Set_Height (600.0);
         Browser_Session.Reload;
         Expect (Asked, "/ppic", "and once it does not");
         Answer ("text/html", Block & "<img src=i.svg>");
         Expect (Asked, "/i.svg", "with its picture still out");
         Expect (Shown, "/ppic 400", "it goes towards where it was left");
         Set_Height (300.0);
         Expect (Shown, "/ppic 400", "a page the reader made longer does not move");
         Set_Height (600.0);

         --  A link that is stopped by one within the page.
         Browser_Session.Go_To (Base & "/slow");
         Expect (Asked, "/slow", "left while its picture is out");
         Browser_Session.Go_To (Base & "/ppic#x");
         Expect (Asked, "/i.svg", "a page come back to asks for it again");
         Answer ("image/svg+xml", Picture);
         Wait_Done;
         Reader_Scrolls (1500.0);
         Browser_Session.Reload;
         Expect (Asked, "/ppic", "an address");
         Answer ("text/html", "", "302 Found", "Location: /pnew" & CRLF);
         Expect (Asked, "/pnew", "that leads elsewhere now");
         Answer ("text/html", Block & Block);
         Wait_Done;
         Expect (Shown, "/pnew#x 0", "is a new page");

         --  Left at its fragment, a page returns to that and not to an
         --  offset.
         Browser_Session.Go_To (Base & "/pfrag#x");
         for Reloaded in Boolean loop
            Expect (Asked, "/pfrag", "a picture above the fragment");
            Answer ("text/html", Block & "<img src=i.svg><div id=x></div>");
            Expect (Asked, "/i.svg", "is asked for");
            if not Reloaded then
               Expect (Shown, "/pfrag#x 1000", "the fragment, without it");
               Browser_Session.Reload;
            end if;
         end loop;
         Answer ("image/svg+xml", Picture);
         Wait_Done;
         Expect (Shown, "/pfrag#x 3000", "Reload stays at the fragment as it arrives");

         --  A fragment in closed details, and the reader past it.
         Browser_Session.Go_To (Base & "/pdet#x");
         for Reloaded in Boolean loop
            Expect (Asked, "/pdet", "details");
            Answer ("text/html", Block & "<details><summary style='height: 20px'>s</summary>"
                    & "<div></div><div id=x></div></details>");
            Wait_Done;
            if not Reloaded then
               Expect (Shown, "/pdet#x 2020", "are opened for a fragment");
               Reader_Scrolls (2300.0);
               Browser_Session.Reload;
            end if;
         end loop;
         Expect (Shown, "/pdet#x 2300", "and again on a return past it");

         Browser_Session.Go_To (Base & "/p#missing");
         Expect (Asked, "/p", "a fragment the page lacks");
         Answer ("text/html", Tall);
         Expect (Asked, "/s.css", "its stylesheet late");
         Reader_Scrolls (879.0);
         Answer ("text/css", "");
         Wait_Done;
         Expect (Shown, "/p#missing 879", "the reader stays");

         --  One stylesheet in, the other failed or stopped.
         for Stopped in Boolean loop
            Browser_Session.Go_To (Base & (if Stopped then "/ptwo?s" else "/ptwo"));
            Expect (Asked, (if Stopped then "/ptwo?s" else "/ptwo"), "two stylesheets");
            Answer ("text/html", "<link rel=stylesheet href=good.css><link rel=stylesheet href=bad.css>"
                    & "<div></div>");
            declare
               Good, Bad : Socket_Type := No_Socket;
            begin
               for K in 1 .. 2 loop
                  if Asked = "/good.css" then
                     Good := Peer;
                  else
                     Bad := Peer;
                  end if;
               end loop;
               Peer := Good;
               Answer ("text/css", "div { height: 3000px }");
               Wait_For ("Loading 1");
               Peer := Bad;
               if Stopped then
                  Browser_Session.Stop;
                  Close_Socket (Peer);
               else
                  Answer ("text/html", "");
                  Wait_Done;
               end if;
            end;
            Frame;
            Reader_Scrolls (500.0);
            Expect (Shown, (if Stopped then "/ptwo?s 500" else "/ptwo 500"),
                    "the one that came styles the page");
         end loop;

         --  A host not reached is tried once more; an answer never is.
         declare
            use type Interfaces.C.int;
            Named : constant String := "http://name.test:" & Port (Port'First + 1 .. Port'Last);
            Asked_Before : Interfaces.C.int;
         begin
            Fake_Lookups (0, 0);
            Asked_Before := Lookups;
            Browser_Session.Go_To (Named & "/p");
            Wait_For ("Failed: The site's name could not be found.");
            Expect (Interfaces.C.int'Image (Lookups - Asked_Before), " 2", "a name not found is looked up twice");

            Fake_Lookups (300, 0);
            Asked_Before := Lookups;
            Browser_Session.Go_To (Named & "/pagain");
            while Lookups = Asked_Before loop
               delay 0.01;
            end loop;
            Fake_Lookups (300, 1);
            Expect (Asked, "/pagain", "found the second time, the page is asked for");
            Answer ("text/html", "here");
            Wait_Done;

            Fake_Lookups (200, 0);
            Asked_Before := Lookups;
            Browser_Session.Go_To (Named & "/pstop");
            delay 0.05;
            Browser_Session.Stop;
            delay 0.6;
            Expect (Interfaces.C.int'Image (Lookups - Asked_Before), " 1", "stopped, it is not tried again");

            Fake_Lookups (0, 0);
            Asked_Before := Lookups;
            Browser_Session.Go_To (Base & "/pmoved");
            Expect (Asked, "/pmoved", "a page that moved");
            Answer ("text/html", "", "302 Found", "Location: http://gone.test/" & CRLF);
            Wait_For ("Failed: The site's name");
            Expect (Interfaces.C.int'Image (Lookups - Asked_Before), " 1", "to a name not found is not asked for again");
            Restore_Lookups;

            Browser_Session.Go_To (Base & "/pcut");
            Expect (Asked, "/pcut", "a server that hangs up");
            Close_Socket (Peer);
            Wait_For ("Failed");
            Expect (Asked (Within => 20), "", "is not asked again");

            --  Nothing listens on a port just let go.
            declare
               Free_Port : Sock_Addr_Type := (Family_Inet, Loopback_Inet_Addr, Any_Port);
               Unused    : Socket_Type;
            begin
               Create_Socket (Unused);
               Bind_Socket (Unused, Free_Port);
               Free_Port := Get_Socket_Name (Unused);
               Close_Socket (Unused);
               Browser_Session.Go_To
                 ("http://127.0.0.1:" & Ada.Strings.Fixed.Trim (Free_Port.Port'Image, Ada.Strings.Both) & "/");
               Wait_For ("Failed: The site refused the connection.");
               Expect (Ada.Strings.Fixed.Head (Adi.Widget.Label.Get_Text (Status), 40),
                       "Failed: The site refused the connection.", "nothing listening");
            end;
         end;

         --  Text is shown as it is, and copies as it was sent.
         declare
            LF     : constant Character := ASCII.LF;
            Source : constant String :=
              "{""a"": ""<b>&amp;""," & LF & ASCII.HT & """caf"
              & Character'Val (16#C3#) & Character'Val (16#A9#) & """:  1}" & LF & LF & "end";
         begin
            for Media of Pages_Of_Text loop
               Browser_Session.Go_To (Base & "/ptext");
               Expect (Asked, "/ptext", "a file of text");
               Check (Ada.Strings.Fixed.Index (To_String (Request), "*/*;q=") > 0, "any type is accepted");
               Answer (Media.all, Source);
               Wait_Done;
               Adi.Widget.Html_View.Select_All (View);
               Expect (Adi.Widget.Html_View.Selected_Text (View), Source, "copied: " & Media.all);
            end loop;
            Browser_Session.Go_To (Base & "/ptext");
            Expect (Asked, "/ptext", "JSON said to be Latin-1");
            Answer ("application/json; charset=iso-8859-1", Source);
            Wait_Done;
            Adi.Widget.Html_View.Select_All (View);
            Expect (Adi.Widget.Html_View.Selected_Text (View), Source, "is UTF-8 still");
         end;
      end;
      Close_Socket (Server);
   end;
   Browser_Net.Stop;

   Put_Line ("Results:" & Passed'Image & " passed," & Failed'Image & " failed");
   if Failed > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
exception
   --  The fetching tasks wait for Stop: without it the program never ends.
   when others =>
      Browser_Net.Stop;
      raise;
end Browser_Tests;
