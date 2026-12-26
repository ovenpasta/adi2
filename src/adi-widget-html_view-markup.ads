--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Strings.Hash;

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

   --  HTML's whitespace, form feed included.
   function Is_HTML_Space (C : Character) return Boolean is
     (Is_Whitespace (C) or else C = ASCII.FF);

   package Name_Sets is new Ada.Containers.Indefinite_Hashed_Sets
     (Element_Type => String, Hash => Ada.Strings.Hash, Equivalent_Elements => "=");

   --  HTML's tokenizer reads a NUL in a tag's name, an attribute or a
   --  style element's text as U+FFFD, and CSS one in a sheet; its tree
   --  builder drops one in HTML text.
   function Has_NUL (S : String) return Boolean;
   function NUL_Replaced (S : String) return String;
   function NUL_Dropped (S : String) return String;

   --  S, each CR LF and each CR alone a line feed, as HTML reads its
   --  input.
   function LF_Newlines (S : String) return String;

   function Is_Block_Tag (Name : String) return Boolean;

   --  The elements HTML's parser has rules for, by their names, and
   --  Unknown for every other.
   type HTML_Tag is
     (Unknown, Tag_A, Tag_Address, Tag_Applet, Tag_Area, Tag_Article, Tag_Aside,
      Tag_B, Tag_Base, Tag_Basefont, Tag_Bgsound, Tag_Big, Tag_Blockquote, Tag_Body,
      Tag_Br, Tag_Button, Tag_Caption, Tag_Center, Tag_Code, Tag_Col, Tag_Colgroup,
      Tag_Dd, Tag_Details, Tag_Dialog, Tag_Dir, Tag_Div, Tag_Dl, Tag_Dt, Tag_Em,
      Tag_Embed, Tag_Fieldset, Tag_Figcaption, Tag_Figure, Tag_Font, Tag_Footer,
      Tag_Form, Tag_Frame, Tag_Frameset, Tag_H1, Tag_H2, Tag_H3, Tag_H4, Tag_H5,
      Tag_H6, Tag_Head, Tag_Header, Tag_Hgroup, Tag_Hr, Tag_Html, Tag_I, Tag_Iframe,
      Tag_Image, Tag_Img, Tag_Input, Tag_Keygen, Tag_Li, Tag_Link, Tag_Listing,
      Tag_Main, Tag_Marquee, Tag_Menu, Tag_Meta, Tag_Nav, Tag_Nobr, Tag_Noembed,
      Tag_Noframes, Tag_Noscript, Tag_Object, Tag_Ol, Tag_Optgroup, Tag_Option, Tag_P,
      Tag_Param, Tag_Plaintext, Tag_Pre, Tag_Rb, Tag_Rp, Tag_Rt, Tag_Rtc, Tag_Ruby,
      Tag_S, Tag_Script, Tag_Search, Tag_Section, Tag_Select, Tag_Small, Tag_Source,
      Tag_Strike, Tag_Strong, Tag_Style, Tag_Summary, Tag_Svg, Tag_Table, Tag_Tbody,
      Tag_Td, Tag_Template, Tag_Textarea, Tag_Tfoot, Tag_Th, Tag_Thead, Tag_Title,
      Tag_Tr, Tag_Track, Tag_Tt, Tag_U, Tag_Ul, Tag_Wbr, Tag_Xmp);

   --  The element Name, in lower case, names; and its name.
   function Tag_Of (Name : String) return HTML_Tag;
   function Name_Of (Tag : HTML_Tag) return String
     with Pre => Tag /= Unknown;

   subtype Cell_Tag is HTML_Tag with Static_Predicate => Cell_Tag in Tag_Td | Tag_Th;
   subtype Row_Group_Tag is HTML_Tag
     with Static_Predicate => Row_Group_Tag in Tag_Tbody | Tag_Tfoot | Tag_Thead;
   --  The elements a table's own rules place.
   subtype Table_Part_Tag is HTML_Tag
     with Static_Predicate =>
       Table_Part_Tag in Cell_Tag | Row_Group_Tag | Tag_Tr | Tag_Caption | Tag_Col | Tag_Colgroup;
   subtype Heading_Tag is HTML_Tag range Tag_H1 .. Tag_H6;
   --  HTML's formatting elements.
   subtype Formatting_Tag is HTML_Tag
     with Static_Predicate =>
       Formatting_Tag in Tag_A | Tag_B | Tag_Big | Tag_Code | Tag_Em | Tag_Font | Tag_I | Tag_Nobr
                       | Tag_S | Tag_Small | Tag_Strike | Tag_Strong | Tag_Tt | Tag_U;
   --  Those whose end tags HTML implies.
   subtype Implied_End_Tag is HTML_Tag
     with Static_Predicate =>
       Implied_End_Tag in Tag_Dd | Tag_Dt | Tag_Li | Tag_Optgroup | Tag_Option | Tag_P
                        | Tag_Rb | Tag_Rp | Tag_Rt | Tag_Rtc;
   --  Those that open a block, closing a p before them, and that their
   --  end tag closes when in scope.
   subtype Block_Tag is HTML_Tag
     with Static_Predicate =>
       Block_Tag in Tag_Address | Tag_Article | Tag_Aside | Tag_Blockquote | Tag_Center | Tag_Details
                  | Tag_Dialog | Tag_Dir | Tag_Div | Tag_Dl | Tag_Fieldset | Tag_Figcaption | Tag_Figure
                  | Tag_Footer | Tag_Header | Tag_Hgroup | Tag_Listing | Tag_Main | Tag_Menu | Tag_Nav
                  | Tag_Ol | Tag_Pre | Tag_Search | Tag_Section | Tag_Summary | Tag_Ul;
   --  Those without content or end tag.
   subtype Void_Tag is HTML_Tag
     with Static_Predicate =>
       Void_Tag in Tag_Area | Tag_Base | Tag_Basefont | Tag_Bgsound | Tag_Br | Tag_Col | Tag_Embed
                 | Tag_Hr | Tag_Img | Tag_Input | Tag_Keygen | Tag_Link | Tag_Meta | Tag_Param
                 | Tag_Source | Tag_Track | Tag_Wbr;
   --  Those whose content is text to their own end tag.
   subtype Text_Tag is HTML_Tag
     with Static_Predicate =>
       Text_Tag in Tag_Iframe | Tag_Noembed | Tag_Noframes | Tag_Script | Tag_Style | Tag_Textarea
                 | Tag_Title | Tag_Xmp;
   --  Those that belong in head when met before the body.
   subtype Head_Content_Tag is HTML_Tag
     with Static_Predicate =>
       Head_Content_Tag in Tag_Base | Tag_Basefont | Tag_Bgsound | Tag_Link | Tag_Meta | Tag_Noframes
                         | Tag_Script | Tag_Style | Tag_Template | Tag_Title;

   --  The > that ends the tag whose name starts at First, or 0: one in a
   --  quoted attribute value ends nothing.
   function Find_Tag_End (Source : String; First : Positive) return Natural;

   --  The last character of the comment whose text starts at First, after
   --  its <!--, or 0 when it never ends.
   function Comment_End (Source : String; First : Positive) return Natural;

   --  Where the end tag of the Text_Tag element Name starts, its text
   --  starting at First; past Source when there is none. A script's is
   --  not one in a script inside <!-- and -->.
   function Text_End (Source : String; First : Positive; Name : String) return Positive;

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

   --  S with its character references decoded and a NUL as U+FFFD, or
   --  dropped when Drop_NUL, as in HTML's text. A NUL ends a reference.
   --  In_Attribute: a reference without a semicolon stays as written
   --  before a letter, a digit or an equals sign.
   function Decode_Entities
     (S            : String;
      Drop_NUL     : Boolean := False;
      In_Attribute : Boolean := False) return String;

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
