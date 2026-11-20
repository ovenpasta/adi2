--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  The document tree read from HTML source, with recovery from malformed
--  markup; its details elements; its style sheets gathered and loaded
--  once it is read.
private package Adi.Widget.Html_View.Parser is

   procedure Parse_HTML (Self : in out Html_View; Source : String);

   --  The details element whose shown summary Index is, or 0.
   function Details_Of_Summary (Self : Html_View; Index : Positive) return Natural;

end Adi.Widget.Html_View.Parser;
