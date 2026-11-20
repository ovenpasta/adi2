--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Ada.Containers.Vectors;
with Adi.Bidi;
with Adi.Bidi.Algorithm;

--  What bidi reordering starts from: each node's directionality, whether
--  the document can need reordering at all, and the levels of a text
--  read as a paragraph of its own.
private package Adi.Widget.Html_View.Bidi_Prep is

   --  Text holds a right-to-left character, an Arabic number or a
   --  right-to-left embedding, override or isolate control.
   function Has_Bidi_Text (Text : String) return Boolean;

   --  Every node's directionality, as HTML gives it: an element's dir
   --  attribute, ltr or rtl, or auto: rtl when the first strong
   --  character of its text (Adi.Bidi) is right-to-left, passing over
   --  the text of bdi, script, style and textarea elements and of
   --  elements with a dir of their own; with none, its parent's; text,
   --  its parent's. The parse root takes the html element's dir, failing
   --  that the body element's, and is ltr without either. And whether
   --  the document holds what bidi reordering needs (Bidi_Possible).
   procedure Note_Directions (Self : in out Html_View)
     with No_Inline;

   --  E's directionality: a node made after the document was read, a
   --  ::before or ::after, and the html element above the parse root
   --  take their parent's and the root's.
   function Is_RTL_Node (Self : Html_View; E : Positive) return Boolean;

   subtype Bidi_Level is Adi.Bidi.Algorithm.Level;

   type Level_Byte is mod 2 ** 8;
   Bidi_RTL_Para : constant Level_Byte := 128;

   package Level_Byte_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Level_Byte);

   --  Text resolved as a paragraph of its own at level Para: Levels
   --  holds one entry per byte, as Bidi_Node's do.
   procedure Resolve_Own_Levels
     (Text   : String;
      Para   : Bidi_Level;
      Levels : out Level_Byte_Vectors.Vector)
     with No_Inline;

   --  The document may hold what bidi reordering changes: a character
   --  that is right-to-left, an Arabic number or a right-to-left
   --  embedding, override or isolate control; an element whose
   --  directionality is rtl; or a style seen giving direction: rtl.
   function Bidi_Possible (Self : Html_View) return Boolean
     with Inline;

end Adi.Widget.Html_View.Bidi_Prep;
