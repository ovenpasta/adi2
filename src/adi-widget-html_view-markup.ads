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

   function Extract_Tag_Name (S : String) return String;

   function Is_Closing_Tag (S : String) return Boolean;

   function Decode_Entities (S : String) return String;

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

   --  A tag's text after its name: the attributes alone.
   function Attribute_Text (Raw_Tag : String) return String;

   --  An HTML dimension attribute: digits with an optional fraction, then
   --  an optional `%`, after leading whitespace; anything after is
   --  ignored. No leading digit yields Unset, and so does zero when
   --  Nonzero (HTML's "rules for parsing nonzero dimension values").
   function Dimension_Attribute
     (S : String; Nonzero : Boolean := False) return Opt_Size.Optional;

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
