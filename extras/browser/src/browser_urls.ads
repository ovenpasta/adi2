--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  URLs as the browser handles them: references resolved against a
--  base (RFC 3986, section 5.2), and the test of which ones it fetches.
package Browser_URLs is

   --  Ref resolved against the absolute URL Base. Bytes outside
   --  printable ASCII, and spaces, are percent-encoded.
   function Resolve (Base, Ref : String) return String;

   --  An http or https URL with a host: the only kind the browser
   --  navigates to or fetches.
   function Is_Web (URL : String) return Boolean;

   --  The scheme, lower case, or "" for none.
   function Scheme_Of (URL : String) return String;

   --  What was typed in the address bar as a URL: https:// is assumed
   --  when no scheme is given. "" for text that cannot be one.
   function From_Input (Text : String) return String;

   function Without_Fragment (URL : String) return String;

   --  Whether going from From to To leaves https for plain http: a
   --  secure page loads nothing that way, and a secure fetch is not
   --  redirected that way.
   function Downgrades (From, To : String) return Boolean is
     (Scheme_Of (From) = "https" and then Scheme_Of (To) = "http");

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  A URL's length: a longer one resolves to "".
   Max_Length : constant := 8192;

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

   --  A numeric IPv4 or IPv6 address, as a resolver gives it, on the
   --  public internet: neither local nor reserved, as for Is_Private.
   function Is_Public_Address (Address : String) return Boolean;

end Browser_URLs;
