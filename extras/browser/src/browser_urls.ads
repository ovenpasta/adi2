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

   --  The longest URL the browser handles; a longer one resolves to "".
   Max_Length : constant := 8192;

   --  The host, lower case, without user info, port or IPv6 brackets.
   function Host_Of (URL : String) return String;

   --  A host on this machine or its local network: localhost, .local
   --  and single-label names, loopback, private, link-local and shared
   --  IPv4 addresses, and IPv6 loopback, unique-local and link-local.
   --  A name that resolves to such an address is not caught here.
   function Is_Private (URL : String) return Boolean;

end Browser_URLs;
