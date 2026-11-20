--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Media;

--  The document's style sheets read into rules: the default sheet and
--  the document's, under the media queries that hold for the view, each
--  rule filed by its subject; and the texts the resource callback
--  answers.
private package Adi.Widget.Html_View.Sheets is

   function Read_File (Path : String) return String;

   function Load_Text_Resource
     (Self : in out Html_View;
      URI  : String) return String;

   --  The viewport media queries are asked about: the content box in
   --  CSS pixels, before the view has a size a common desktop one.
   function Media_Viewport (Self : Html_View) return Adi.CSS_Media.Viewport;

   procedure Load_Combined_CSS
     (Self     : in out Html_View;
      CSS_Text : String);

   --  Whether a media query's answer can change with the view's size.
   function Sized_Query (Media : String) return Boolean;

end Adi.Widget.Html_View.Sheets;
