--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded;

--  A declarative refresh, <meta http-equiv="refresh" content="...">, as
--  HTML's "shared declarative refresh steps" read its content: a delay
--  in seconds, then optionally ";" or ",", "url=" and a URL, quoted or
--  not. Nothing here navigates.
package Adi.HTML_Refresh is

   type Refresh is record
      --  The content parsed.
      Present : Boolean := False;
      --  Whole seconds to wait: a fraction is dropped, and a count past
      --  Natural'Last reads as Natural'Last.
      Seconds : Natural := 0;
      --  The URL as written, not resolved, without tabs, line breaks
      --  and trailing white space; "" reloads the document.
      URL     : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   No_Refresh : constant Refresh := (others => <>);

   --  Content read as the spec has it; No_Refresh when it fails, as
   --  without a leading digit or point, or with junk after the delay.
   function Parse (Content : String) return Refresh;

   --  Whether an http-equiv value names the refresh pragma: "refresh",
   --  ASCII case-insensitively.
   function Is_Refresh (Http_Equiv : String) return Boolean;

end Adi.HTML_Refresh;
