--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  HTML source text read without a view: tag names and classes, start
--  tags and their attributes, character references, the doctype's mode,
--  HTML's attribute microsyntaxes (dimensions, integers, legacy colours
--  and font sizes), and the string helpers the view's units share.
private package Adi.Widget.Html_View.Markup is

   --  A & B, built on the heap: either may be as long as its page.
   function Joined (A, B : String) return String;

   function Lower (S : String) return String;

   function Trimmed (S : String) return String;

   function Is_Whitespace (C : Character) return Boolean
     with Inline;

   --  HTML's tokenizer reads a NUL in a tag's name, an attribute or a
   --  style element's text as U+FFFD, and CSS one in a sheet; its tree
   --  builder drops one in HTML text.
   function Has_NUL (S : String) return Boolean;
   function NUL_Replaced (S : String) return String;
   function NUL_Dropped (S : String) return String;

   function Is_Block_Tag (Name : String) return Boolean;

   --  Whether a start tag Name closes an open element Open, and the
   --  elements, space separated, whose content bounds that search; ""
   --  for a tag that closes nothing.
   function Closed_By (Name, Open : String) return Boolean;

   function Implied_Scope (Name : String) return String;

   function Is_Self_Closing
     (Raw_Tag : String;
      Name    : String) return Boolean;

   function Find_Tag_End
     (Source   : String;
      Open_Pos : Positive) return Natural;

   --  Whitespace, comments and processing instructions may come before
   --  the doctype; anything else first, or none, is quirks.
   function Document_Mode_Of (Source : String) return Document_Mode;

   --  S with ASCII letters in lower case, as HTML folds names; other
   --  bytes as they are.
   function ASCII_Lower (S : String) return String;

   --  A tag's name as written, after < and any /, to HTML's white space
   --  (form feed among it), a / or a >, a NUL in it U+FFFD;
   --  Extract_Tag_Name in ASCII lower case. NULs False: S holds none
   --  (its source has none), and it is not searched for one.
   function Raw_Tag_Name (S : String; NULs : Boolean := True) return String;
   function Extract_Tag_Name (S : String; NULs : Boolean := True) return String;

   function Is_Closing_Tag (S : String) return Boolean;

   --  S with its character references decoded and a NUL as U+FFFD, or
   --  dropped when Drop_NUL, as in HTML's text. A NUL ends a reference.
   function Decode_Entities (S : String; Drop_NUL : Boolean := False) return String;

   --  Each attribute of a tag's text in the order written, its name in
   --  lower case and its value as written, Tag_Content (First .. Last)
   --  (empty for one written without a value), until Process sets Stop.
   procedure Scan_Attributes
     (Tag_Content : String;
      Process     : not null access procedure
        (Key : String; First : Positive; Last : Natural; Stop : out Boolean));

   --  The value of attribute Name in a tag's text, character references
   --  decoded; Found False when the tag has none. An attribute written
   --  without a value is found, with value "".
   function Find_Attribute
     (Tag_Content : String;
      Name        : String;
      Found       : out Boolean) return String;

   --  The value of attribute Name in a tag's text, or "" when it has none.
   function Extract_Attribute
     (Tag_Content : String;
      Name        : String) return String;

   --  A tag's text after its name: the attributes alone, a NUL in them
   --  U+FFFD. NULs as for Raw_Tag_Name.
   function Attribute_Text (Raw_Tag : String; NULs : Boolean := True) return String;

   ---------------------------------------------------------------------------
   --  Foreign content: HTML's "rules for parsing tokens in foreign content"
   --  for SVG.
   ---------------------------------------------------------------------------

   --  An SVG element's name as HTML's parser spells it: Name, lower case,
   --  through its SVG tag-name table (foreignobject is foreignObject).
   function SVG_Tag_Name (Name : String) return String;

   --  An SVG element's attribute name as HTML's parser spells it: Name,
   --  lower case, through its SVG attribute table (viewbox is viewBox).
   function SVG_Attribute_Name (Name : String) return String;

   --  The namespace HTML's parser gives a foreign element's attribute
   --  named Name (xlink:href is XLink's href, xmlns:xlink XMLNS's xlink);
   --  the view keeps the name with its prefix, which says which.
   type Attribute_Namespace is (No_Namespace, XLink_Namespace, XML_Namespace, XMLNS_Namespace);
   function Foreign_Attribute_Namespace (Name : String) return Attribute_Namespace;

   --  Whether a start tag Name (lower case), Raw_Tag its text, ends
   --  foreign content: b, div, p, ... and font with color, face or size.
   function Breaks_Out (Name, Raw_Tag : String) return Boolean;

   --  A foreign start tag's attributes as HTML's tokenizer reads them, each
   --  written ` name="value"`: the name lower case through
   --  SVG_Attribute_Name, the first of duplicates kept, the value's
   --  character references decoded and written back escaped (&, ", <, >,
   --  tab and line breaks as references), a NUL in either U+FFFD.
   --  Self_Closing when a / ends the tag outside an unquoted value. NULs
   --  as for Raw_Tag_Name.
   procedure Read_Foreign_Tag
     (Raw_Tag      : String;
      Attributes   : out Unbounded_String;
      Self_Closing : out Boolean;
      NULs         : Boolean := True);

   --  An HTML dimension attribute: digits with an optional fraction, then
   --  an optional `%`, after leading whitespace; anything after is
   --  ignored. No leading digit yields Unset, and so does zero when
   --  Nonzero (HTML's "rules for parsing nonzero dimension values").
   function Dimension_Attribute
     (S : String; Nonzero : Boolean := False) return Opt_Size.Optional;

   --  An HTML integer: leading whitespace, an optional sign, then
   --  digits; anything after them is ignored.
   function Parse_Integer
     (Text  : String;
      Value : out Integer) return Boolean;

   --  HTML's rules for parsing non-negative integers: whitespace, an
   --  optional sign, digits; anything after is ignored. False for no
   --  digits or a value below zero.
   function Integer_Attribute (S : String; Value : out Natural) return Boolean;

   --  HTML's rules for parsing a legacy colour value (bgcolor, text,
   --  color, ...): a named colour, #rgb, or else any text read leniently
   --  as hex digits, past Max_Legacy_Color_Length ignored. False for
   --  none or transparent.
   function Legacy_Color (Value : String; Result : out Color_Value) return Boolean;

   --  HTML's rules for parsing a legacy font size (font's size): 1 to 7,
   --  or relative to 3 with a sign; as the CSS absolute size keywords
   --  x-small to xxx-large, in pixels.
   function Legacy_Font_Size (S : String; Size_Px : out Natural) return Boolean;

end Adi.Widget.Html_View.Markup;
