--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded;

--  URLs as the browser handles them: references resolved against a
--  base (RFC 3986, section 5.2), what the address bar's text asks for,
--  and the tests of which ones it fetches and follows.
package Browser_URLs is

   --  Ref resolved against the absolute URL Base. Bytes outside
   --  printable ASCII, and spaces, are percent-encoded.
   function Resolve (Base, Ref : String) return String;

   --  An http or https URL with a host: the only kind the browser
   --  navigates to or fetches.
   function Is_Web (URL : String) return Boolean;

   --  The scheme, lower case, or "" for none.
   function Scheme_Of (URL : String) return String;

   --  What the address bar's text asks for, read as Chrome and Firefox
   --  read it, surrounding white space aside:
   --  - a leading ?: a search for the rest;
   --  - any scheme followed by //, or a known one: http and https
   --    navigate (http:host as http://host), any other is refused; a
   --    known one without // and with white space is a search; a typed
   --    URL whose host holds a space or a % is refused;
   --  - white space inside, a no-break or ideographic space among it:
   --    a search;
   --  - user:password@host as the first word, white space after it or
   --    not: refused, Credentials (a password with a space in it is not
   --    recognised, and is searched); user@host: a search;
   --  - dotted digits that are no canonical dotted quad, with a port,
   --    a path or four parts: refused;
   --  - localhost, a dotted quad, a bracketed IPv6 address, a host
   --    with a port or followed by a path: navigate;
   --  - a dotted name whose last label is a top-level domain of the
   --    root zone (Browser_TLDs), or .local, .internal or .localhost:
   --    navigate;
   --  - anything else, a single word among it: a search.
   --  A host without a scheme gets http:// when Is_Private, else
   --  https://. Any host navigated to is lower-cased, its U+3002,
   --  U+FF0E and U+FF61 read as dots and its non-ASCII labels punycoded
   --  (ASCII, Latin-1, Greek and Cyrillic upper case folded; no other
   --  IDNA mapping). Nothing is resolved in DNS.
   type Input_Kind is (Navigate, Search, Refuse);
   type Input is record
      Kind        : Input_Kind := Refuse;
      --  Navigate: the URL. Search: the query. Refuse: the scheme
      --  refused, lower case, or "" for text that is no address.
      Text        : Ada.Strings.Unbounded.Unbounded_String;
      --  Navigate: the text named its scheme.
      Explicit    : Boolean := False;
      --  Refuse: the text looks like a user name and password.
      Credentials : Boolean := False;
   end record;
   function Classify (Text : String) return Input;

   --  Whether Label, ASCII case-insensitively, is a top-level domain of
   --  the root zone; a non-ASCII one as its punycode.
   function Is_TLD (Label : String) return Boolean;

   --  Label, UTF-8, as an IDNA A-label ("xn--" and its punycode, RFC
   --  3492) with upper case folded as Classify says; Label itself when
   --  ASCII, lower-cased. "" when it is not UTF-8 or the result is
   --  longer than Max_Label_Length.
   function To_ASCII_Label (Label : String) return String;

   --  The search engine the browser starts with: DuckDuckGo's HTML
   --  results, with its redirect off (kd=-1) so results link straight
   --  to their sites.
   Default_Search_Engine : constant String := "https://html.duckduckgo.com/html/?q=%s&kd=-1";

   --  Template with its first %s replaced by Query, percent-encoded as
   --  its UTF-8 bytes, a space as +. "" for an empty Query, when that
   --  %s is not past the template's host (in its path, query or
   --  fragment), or when the result is no http or https URL or longer
   --  than Max_Length.
   function Search_URL (Template, Query : String) return String;

   --  A template Search_URL makes a URL of.
   function Is_Search_Template (Template : String) return Boolean is
     (Search_URL (Template, "q") /= "");

   function Without_Fragment (URL : String) return String;
   --  What follows its #, as written; "" without one.
   function Fragment_Of (URL : String) return String;
   --  Fragment percent-decoded, as the bytes of its UTF-8; a malformed
   --  escape in it stays as it is.
   function Decoded_Fragment (Fragment : String) return String;

   --  Whether a link on the page at From to To goes to a place in that
   --  page, with nothing to fetch: To differs by its fragment at most,
   --  and has one.
   function Is_Within_Page (From, To : String) return Boolean is
     (Without_Fragment (From) = Without_Fragment (To) and then Without_Fragment (To) /= To);

   --  Whether going from From to To leaves https for plain http: a
   --  secure page loads nothing that way, and a secure fetch is not
   --  redirected that way.
   function Downgrades (From, To : String) return Boolean is
     (Scheme_Of (From) = "https" and then Scheme_Of (To) = "http");

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  A URL's length: a longer one resolves to "", and longer typed
   --  text is refused.
   Max_Length : constant := 8192;
   --  A host name label's length, DNS's own: a longer non-ASCII label is
   --  not converted to punycode, and typed text holding it is searched.
   Max_Label_Length : constant := 63;

   --  The host, lower case, without user info, port or IPv6 brackets.
   function Host_Of (URL : String) return String;

   --  A host that may be on this machine or its local network: what a
   --  public page is kept from. Fails closed: besides the local hosts of
   --  Is_Local, an empty host, a percent-encoded one, one with an empty
   --  label, any host ending in a number other than a canonical dotted
   --  quad, an IPv6 address that does not parse, and reserved, shared,
   --  benchmark, multicast and documentation ranges, IPv4 or IPv6.
   --  A name that resolves to a local address is not caught here.
   function Is_Private (URL : String) return Boolean;

   --  A host known to be on this machine or its local network: localhost,
   --  .local, .internal, .home.arpa and single-label names; loopback,
   --  private and link-local addresses, IPv4 or IPv6, or IPv4 carried in
   --  IPv6. Only such a host is let reach others like it.
   function Is_Local (URL : String) return Boolean;

   --  A page at URL may reach this machine and its network: its host is
   --  private by name (Is_Private, local names among them) and was
   --  dialled at private addresses only. A public name never is,
   --  whatever it resolves to, nor a local-looking name that resolved
   --  to a public address.
   function Is_Local_Page (URL : String; Dialled_Private : Boolean) return Boolean;

   --  Whether a request follows a redirect from From, dialled at a
   --  public address when Dialled_Public says so, to To. Public_Origin
   --  says whether a hop so far was public, by its name or by where it
   --  was dialled, From included once this returns: after one, a request
   --  that Allow_Private let reach the local network may not any more.
   function Follows_Redirect
     (From, To       : String;
      Dialled_Public : Boolean;
      Allow_Private  : Boolean;
      Public_Origin  : in out Boolean) return Boolean;

   --  A refresh a page declares (Adi.HTML_Refresh) that waits at most
   --  this many seconds is followed at once; a longer one is offered.
   Refresh_Wait : constant := 1;

   --  What a page at From does with the refresh it declares to To,
   --  resolved against it, after Seconds; Dialled_Public and
   --  Public_Origin as for Follows_Redirect, after the page's own
   --  redirects. A refresh counts as a redirect: Hops_Left are those the
   --  navigation has left.
   type Refresh_Action is
     (Ignore,          --  none: To is "" or From itself, a reload
      Follow,          --  go to To now, in the page's place
      Offer_Later,     --  only offer To: it waits past Refresh_Wait
      Offer_Insecure,  --  only offer To: it leaves https for http
      Offer_Spent,     --  only offer To: no redirect is left
      Refuse_Scheme,   --  To is no http or https URL
      Refuse_Private); --  To is a private host after a public hop
   function Follows_Refresh
     (From, To       : String;
      Seconds        : Natural;
      Dialled_Public : Boolean;
      Hops_Left      : Natural;
      Public_Origin  : in out Boolean) return Refresh_Action;

   --  Whether a failed page offers a search for the text typed for it:
   --  text named no scheme (Typed is "" otherwise), its host's name did
   --  not resolve, and no redirect or refresh led elsewhere first.
   function Offers_Search
     (Typed : String; Name_Unknown : Boolean; Hops : Natural) return Boolean is
     (Typed /= "" and then Name_Unknown and then Hops = 0);

   --  Whether an AHT transport error's message is of a host name's
   --  lookup, failed or timed out. AHT says so only in its message:
   --  AHT.Transport.TCP.Connect (src/aht-transport-tcp.adb of the AHT
   --  pinned in extras/browser/alire.toml) raises Transport_Error with
   --  "...: DNS lookup failed" and Timeout_Error with "...: DNS lookup
   --  did not answer within ...", over https too: the TLS transports
   --  let what TCP.Connect raises through.
   function Is_Name_Lookup_Failure (Message : String) return Boolean;
   Name_Lookup_Marker : constant String := ": DNS lookup ";

   --  The same of a connection no address answered in time.
   function Is_Connect_Timeout (Message : String) return Boolean;
   Connect_Timeout_Marker : constant String := "TCP connect timed out: ";

   --  A numeric IPv4 or IPv6 address, as a resolver gives it, on the
   --  public internet: neither local nor reserved, as for Is_Private.
   function Is_Public_Address (Address : String) return Boolean;

end Browser_URLs;
