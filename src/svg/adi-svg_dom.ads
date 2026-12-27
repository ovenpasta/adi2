--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 AND MIT
--
--  Ported from plutosvg, Copyright (c) 2020-2026 Samuel Ugochukwu (MIT).

pragma Ada_2022;

private with Adi.VG.Buffers;

--  An SVG document as a tree to read, edit and write back. Load keeps
--  every element, attribute and text of the source; names and values
--  stay in one text buffer, nodes and attributes in arrays, so a node is
--  an index and a document a handful of allocations. Adi.SVG_DOM.Drawing
--  draws one.
package Adi.SVG_DOM with SPARK_Mode, Always_Terminates is

   --  Its owner frees it.
   type Document is limited private;
   type Document_Access is access Document;

   --  Good for the life of its document, or until Load or Clear. Every call takes any
   --  Node: one that is not in Doc has no name, links or attributes, and
   --  edits leave it alone.
   type Node is private;
   No_Node : constant Node;

   --  What an element is to SVG: Other for any this library does not
   --  draw. Text is no element.
   type Node_Kind is
     (Text_Node, Other,
      Anchor, Circle, Clip_Path, Definitions, Ellipse, Group, Image, Line,
      Linear_Gradient, Path, Polygon, Polyline, Radial_Gradient, Rectangle,
      Stop, SVG, Symbol, Use_Element);

   --  Source replaces what Doc held. False, and Doc empty, when it is not
   --  well-formed XML, its root not an svg, or it is past Max_Source.
   procedure Load (Doc : in out Document; Source : String; Loaded : out Boolean);

   --  Listed in docs/limits.md.
   Max_Source : constant := 2 ** 27;
   --  What a document holds: its source, decoded values and edits.
   Max_Text   : constant := 2 ** 28;

   procedure Free (Doc : in out Document);

   ---------------------------------------------------------------------
   --  Reading
   ---------------------------------------------------------------------

   function Root (Doc : Document) return Node;
   function Kind (Doc : Document; N : Node) return Node_Kind;
   --  As written, prefix included; empty for text.
   function Name (Doc : Document; N : Node) return String;

   function Parent (Doc : Document; N : Node) return Node;
   function First_Child (Doc : Document; N : Node) return Node;
   function Next_Sibling (Doc : Document; N : Node) return Node;

   --  The node after N in document order within Top, for walking a tree
   --  without recursion: N's own children left out with Skip, No_Node
   --  after the last.
   function Following
     (Doc : Document; N, Top : Node; Skip : Boolean := False) return Node;

   --  The first element in the tree with the id; No_Node without one. It
   --  walks the tree after an edit, until Prepare.
   function Find (Doc : Document; Id : String) return Node;
   procedure Prepare (Doc : in out Document);

   function Has_Attribute
     (Doc : Document; N : Node; Name : String) return Boolean;
   --  Its references decoded; empty without one.
   function Attribute (Doc : Document; N : Node; Name : String) return String;

   --  By position, in the source's order; past the last, an empty name.
   function Attribute_Count (Doc : Document; N : Node) return Natural;
   function Attribute_Name
     (Doc : Document; N : Node; Index : Positive) return String;

   --  N's text, and its descendants', in order.
   function Text (Doc : Document; N : Node) return String;

   --  N as XML; with Children_Only, what is inside it.
   function To_Source
     (Doc : Document; N : Node; Children_Only : Boolean := False) return String;

   ---------------------------------------------------------------------
   --  Editing
   ---------------------------------------------------------------------

   --  A document of an empty svg, in place of what Doc held.
   procedure Clear (Doc : in out Document);

   --  Outside the tree until inserted; No_Node when Doc is full.
   procedure New_Element (Doc : in out Document; Name : String; Result : out Node);
   procedure New_Text (Doc : in out Document; Value : String; Result : out Node);

   --  Whether Child may go in Parent: it is outside the tree, and does not
   --  hold Parent.
   function Can_Insert (Doc : Document; Parent, Child : Node) return Boolean;

   --  Child as Parent's child before Before, last with No_Node; nothing
   --  when it may not go there.
   procedure Insert
     (Doc : in out Document; Parent, Child : Node; Before : Node := No_Node);

   --  N, with what it holds, out of the tree; it may be inserted again.
   procedure Remove (Doc : in out Document; N : Node);

   --  Nothing when Doc is full.
   procedure Set_Attribute
     (Doc : in out Document; N : Node; Name, Value : String);
   procedure Remove_Attribute (Doc : in out Document; N : Node; Name : String);

private

   type Node is new Natural;
   No_Node : constant Node := 0;

   --  The attributes drawing reads, in the order of their names, which
   --  Attribute_Id searches. No_Attribute is any other.
   type Attribute_Id is
     (No_Attribute,
      A_Clip_Path, A_Clip_Rule, A_Clip_Path_Units, A_Color, A_CX, A_CY, A_D,
      A_Display, A_Fill, A_Fill_Opacity, A_Fill_Rule, A_Font_Size, A_FX, A_FY,
      A_Gradient_Transform, A_Gradient_Units, A_Height, A_Href, A_Id, A_Offset,
      A_Opacity, A_Overflow, A_Points, A_Preserve_Aspect_Ratio, A_R, A_RX, A_RY,
      A_Spread_Method, A_Stop_Color, A_Stop_Opacity, A_Stroke,
      A_Stroke_Dash_Array, A_Stroke_Dash_Offset, A_Stroke_Line_Cap,
      A_Stroke_Line_Join, A_Stroke_Miter_Limit, A_Stroke_Opacity,
      A_Stroke_Width, A_Style, A_Transform, A_View_Box, A_Visibility, A_Width,
      A_X, A_X1, A_X2, A_XLink_Href, A_Y, A_Y1, A_Y2);
   subtype Known_Attribute is
     Attribute_Id range Attribute_Id'Succ (No_Attribute) .. Attribute_Id'Last;

   --  The ones a style attribute may declare in SVG's own syntax.
   function Is_Property (Id : Attribute_Id) return Boolean is
     (Id in A_Clip_Path | A_Clip_Rule | A_Color | A_CX | A_CY | A_Display
          | A_Fill .. A_Font_Size | A_Height | A_Opacity | A_Overflow
          | A_R .. A_RY | A_Stop_Color .. A_Stroke_Width | A_Visibility
          | A_Width | A_X | A_Y);

   --  A slice of the document's text.
   type Span is record
      First : Positive := 1;
      Last  : Natural := 0;
   end record;

   --  Attributes and nodes link by index; 0 ends a list.
   type Attribute_Record is record
      Id          : Attribute_Id := No_Attribute;
      --  A declaration of the style attribute, not an attribute.
      In_Style    : Boolean := False;
      Name, Value : Span;
      --  Where the room Value was given ends, when it no longer fills it.
      Room        : Natural := 0;
      Next        : Natural := 0;
      --  In the list of those drawing reads, the latest first.
      Next_Known  : Natural := 0;
   end record;

   type Node_Record is record
      Kind                                          : Node_Kind := Other;
      --  An element's name, a text's characters.
      Text                                          : Span;
      Parent, First_Child, Last_Child, Previous, Next : Node := No_Node;
      First_Attribute, Last_Attribute               : Natural := 0;
      --  At most one for each Known_Attribute, and one its style declares.
      First_Known                                   : Natural := 0;
      --  Its place in the tree, at Prepare.
      Order                                         : Natural := 0;
   end record;

   package Text_Buffers is new Adi.VG.Buffers (Character, ' ', Max_Text);
   package Node_Buffers is new Adi.VG.Buffers (Node_Record, (others => <>));
   package Attribute_Buffers is
     new Adi.VG.Buffers (Attribute_Record, (others => <>));
   package Index_Buffers is new Adi.VG.Buffers (Node, 0);

   type Document is limited record
      Text       : Text_Buffers.Buffer;
      Nodes      : Node_Buffers.Buffer;
      Attributes : Attribute_Buffers.Buffer;
      Root       : Node := No_Node;
      --  Elements with an id, by it, then in the tree's order; good while
      --  Indexed.
      Ids        : Index_Buffers.Buffer;
      Indexed    : Boolean := False;
   end record;

   --  Empty for a span that is not in Doc.
   function Slice (Doc : Document; S : Span) return String is
     (if S.First <= S.Last and then S.Last <= Doc.Text.Count
      then String (Doc.Text.Data (S.First .. S.Last)) else "")
     with Post => Slice'Result'First >= 1 and then Slice'Result'Last < Positive'Last;

   --  The value drawing reads for Id: a style declaration's over the
   --  attribute's, without white space around it. (1, 0) without one.
   No_Span : constant Span := (1, 0);
   function Value_Of (Doc : Document; N : Node; Id : Known_Attribute) return Span;
   function Is_Set (Doc : Document; N : Node; Id : Known_Attribute) return Boolean;

end Adi.SVG_DOM;
