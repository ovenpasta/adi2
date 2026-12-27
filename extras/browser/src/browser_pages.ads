--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What the browser shows, and what it makes of the bytes it gets:
--  pages of its own, text from the network made safe to show, and the
--  kind of an image before anything decodes it. Sniffing and sizing an
--  image use neither the heap nor the secondary stack: they carry
--  Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations).
package Browser_Pages is

   --  S with the characters HTML gives meaning to escaped.
   function Escape (S : String) return String;

   --  A page of the browser's own, telling the reader why there is no
   --  page, with a link to Link_URL reading Link_Text when both are
   --  given. All are text, escaped here.
   function Message_Page
     (Title, Detail : String; Link_Text, Link_URL : String := "") return String;

   --  The page shown in place of one the view could not display (its
   --  failure document): a Message_Page.
   function Failure_Page return String;
   Failure_Title : constant String := "This page could not be displayed";

   --  HTML with a bar of the browser's own at the top of its body,
   --  saying Text and linking to Link_URL with Link_Text (both text,
   --  escaped here): just after the first <body> tag, or at the end
   --  without one.
   function With_Notice (HTML, Text, Link_Text, Link_URL : String) return String;

   --  What a bar offering a refresh that waits Seconds says: the count
   --  up to Max_Shown_Delay, past it "more than an hour".
   function Refresh_Delay_Text (Seconds : Natural) return String;
   Max_Shown_Delay : constant := 3600;

   --  Plain text shown as it is.
   function Text_Page (Text : String) return String;

   --  What a page of Media_Type is shown as: Markup as HTML, Text as it
   --  is (Text_Page), Unknown not at all. Without a type its bytes say,
   --  as the MIME Sniffing Standard reads them (7.1).
   type Page_Form is (Markup, Text, Picture, Unknown);
   function Form_Of (Media_Type, Data : String) return Page_Form;

   --  The media type of a Content-Type value, lower case, without
   --  parameters; and its charset parameter, lower case, or "".
   function Media_Type_Of (Content_Type : String) return String;
   function Charset_Of (Content_Type : String) return String;

   --  Data in Charset as UTF-8: Latin-1 and Windows-1252 converted,
   --  anything else taken as UTF-8, as what starts with its byte order
   --  mark is, which is left out. Sequences that are not UTF-8, and NUL,
   --  become U+FFFD.
   function To_UTF8 (Data : String; Charset : String) return String;

   --  What an image claims to be and its first bytes agree on, or
   --  without a type what they say of a raster one. None for anything
   --  the browser will not decode.
   type Image_Kind is (None, Raster, SVG);
   function Sniff_Image (Data : String; Media_Type : String) return Image_Kind
     with Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  Whether an image's own header keeps it to a size worth decoding:
   --  at most Max_Pixels for a PNG, GIF or JPEG, read before anything
   --  decodes it, and no side over Max_SVG_Side for an SVG's declared
   --  size or viewBox. A tiny file can declare an enormous image.
   Max_Pixels   : constant := 16 * 2**20;
   Max_SVG_Side : constant := 8192.0;
   function Size_Acceptable (Data : String; Kind : Image_Kind) return Boolean
     with Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

   --  The pixels an image will decode to, read from its header as above;
   --  0 for one that is not acceptable.
   function Image_Pixels (Data : String; Kind : Image_Kind) return Natural
     with Local_Restrictions => (No_Secondary_Stack, No_Heap_Allocations);

end Browser_Pages;
