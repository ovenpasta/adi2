--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with Adi.SVG;
with Adi.SVG_DOM;           use Adi.SVG_DOM;
with Adi.SVG_DOM.Drawing;
with Adi.SDL;               use Adi.SDL;
with Adi.VG;                use Adi.VG;
with Interfaces.C.Extensions;
with Recording_Canvases;
with Test_Support;          use Test_Support;

--  The SVG tree, its drawing on a canvas that is not the software one, and
--  the pixels of what SVG 2 asks beyond plain shapes.
procedure SVG_DOM_Test is

   use type Interfaces.C.Extensions.Unsigned_32;

   package Draw is new Adi.SVG_DOM.Drawing
     (Recording_Canvases.Target, Adi.SVG.Pixel_Count, Adi.SVG.Decode);

   function Load (Source : String) return Adi.SVG.Document_Access is
     (Adi.SVG.Load_From_String ("<svg xmlns='http://www.w3.org/2000/svg' "
                                & "width='10' height='10'>" & Source & "</svg>"));

   procedure Free is new Ada.Unchecked_Deallocation
     (Adi.SVG.Document'Class, Adi.SVG.Document_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Adi.SVG.Pixel_Buffer, Adi.SVG.Pixel_Buffer_Access);

   --  Pixel X, Y of Source, 10 by 10, is Expected, each channel within 2.
   procedure Expect (Source : String; X, Y : Natural; Expected : Uint32; Msg : String) is
      Doc    : Adi.SVG.Document_Access := Load (Source);
      Pixels : Adi.SVG.Pixel_Buffer_Access;
      Near   : Boolean := True;

      function Channel (P : Uint32; Shift : Natural) return Integer is
        (Integer (P / 2 ** Shift mod 256));
   begin
      if not Adi.SVG.Is_Valid (Doc.all) then
         Assert (False, Msg & ": does not load");
         return;
      end if;
      Pixels := Adi.SVG.Render_ARGB32 (Doc.all, 10, 10);
      for I in 0 .. 3 loop
         Near := Near
           and then abs (Channel (Pixels (Y * 10 + X), 8 * I)
                         - Channel (Expected, 8 * I)) <= 2;
      end loop;
      Assert (Near, Msg & ": got" & Pixels (Y * 10 + X)'Image);
      Free (Pixels);
      Adi.SVG.Destroy (Doc.all);
      Free (Doc);
   end Expect;

   Red   : constant := 16#FFFF_0000#;
   Green : constant := 16#FF00_FF00#;
   Clear : constant := 0;

   function Loads (Doc : in out Document; Source : String) return Boolean is
      Loaded : Boolean;
   begin
      Load (Doc, Source, Loaded);
      return Loaded;
   end Loads;

   procedure Test_Tree is
      Doc  : Document;
      G, R : Node;
   begin
      Section ("tree");
      Assert (Loads (Doc, "<?xml version='1.0'?><!DOCTYPE svg><svg><!-- c --><g id='a&amp;b'>"
                        & "<title>x &lt; y</title><rect id='r' width='4' data-n='1'/></g></svg>"),
              "loads");
      G := Find (Doc, "a&b");
      R := Find (Doc, "r");
      Assert (G /= No_Node and then Kind (Doc, G) = Group and then Name (Doc, G) = "g",
              "found by an id with a reference in it");
      Assert (Parent (Doc, R) = G and then Parent (Doc, G) = Root (Doc), "parents");
      Assert (Next_Sibling (Doc, First_Child (Doc, G)) = R, "children in order");
      Assert (Text (Doc, G) = "x < y", "text is kept: " & Text (Doc, G));
      Assert (Attribute (Doc, R, "data-n") = "1" and then not Has_Attribute (Doc, R, "x"),
              "attributes, known or not");
      Assert (Attribute_Count (Doc, R) = 3 and then Attribute_Name (Doc, R, 2) = "width",
              "attributes by position");

      Set_Attribute (Doc, R, "width", "a""<&");
      Set_Attribute (Doc, R, "id", "q");
      Assert (Find (Doc, "r") = No_Node and then Find (Doc, "q") = R, "an id changed is found");
      declare
         Copy : Document;
      begin
         Assert (Loads (Copy, To_Source (Doc, Root (Doc)))
                 and then Attribute (Copy, Find (Copy, "q"), "width") = "a""<&"
                 and then To_Source (Copy, Root (Copy)) = To_Source (Doc, Root (Doc)),
                 "written source loads the same: " & To_Source (Doc, Root (Doc)));
         Free (Copy);
      end;
      Assert (not Can_Insert (Doc, R, G), "a node does not go in what it holds");
      Remove (Doc, G);
      Assert (Find (Doc, "q") = No_Node and then First_Child (Doc, Root (Doc)) = No_Node,
              "removed with what it holds");
      Insert (Doc, Root (Doc), G);
      Assert (Find (Doc, "q") = R, "and inserted again");

      declare
         function "+" (S : String) return Unbounded_String renames To_Unbounded_String;
         Bad : constant array (Positive range <>) of Unbounded_String :=
           [+"", +"text", +"<svg", +"<svg><g></svg>", +"<html/>", +"<svg a=1/>"];
      begin
         for Source of Bad loop
            Assert (not Loads (Doc, To_String (Source)), "does not load: " & To_String (Source));
         end loop;
      end;
      Free (Doc);
   end Test_Tree;

   procedure Test_Edits_Draw is
      Doc    : Adi.SVG.Document_Access := Load ("");
      Pixels : Adi.SVG.Pixel_Buffer_Access;
      R      : Node;
   begin
      Section ("edits draw");
      declare
         Tree : Document renames Adi.SVG.Tree (Doc.all).all;
      begin
         New_Element (Tree, "rect", R);
         Set_Attribute (Tree, R, "width", "5");
         Set_Attribute (Tree, R, "height", "10");
         Set_Attribute (Tree, R, "fill", "#f00");
         Insert (Tree, Root (Tree), R);
         Pixels := Adi.SVG.Render_ARGB32 (Doc.all, 10, 10);
         Assert (Pixels (2) = Red and then Pixels (7) = Clear, "a new element draws");
         Free (Pixels);
         Set_Attribute (Tree, R, "fill", "#0f0");
         Pixels := Adi.SVG.Render_ARGB32 (Doc.all, 10, 10);
         Assert (Pixels (2) = Green, "and as its attributes become");
         Free (Pixels);
      end;
      Adi.SVG.Destroy (Doc.all);
      Free (Doc);
   end Test_Edits_Draw;

   procedure Test_Canvas is
      Doc    : Document;
      Canvas : Recording_Canvases.Canvas;
   begin
      Section ("another canvas");
      Assert (Loads (Doc, "<svg width='10' height='10'><clipPath id='c'><circle r='5'/></clipPath>"
         & "<g opacity='.5' clip-path='url(#c)'><rect id='r' x='1' y='2' width='3' height='4' "
         & "transform='translate(1)' stroke='red' stroke-width='2' stroke-dasharray='1 2'/>"
         & "</g></svg>"), "loads");
      Draw.Draw (Doc, Canvas, Scaling (2.0, 2.0));
      Assert (Canvas.Log
              = "begin-clip add-clip(-10,-10,20,20) end-clip push-layer(50) "
                & "fill(4,4,6,8 #000000) stroke(4,4,6,8 #FF0000 w2 d2) "
                & "pop-layer pop-clip ",
              "calls in order, mapped to the device: " & To_String (Canvas.Log));
      Free (Doc);
   end Test_Canvas;

   procedure Test_Pixels is
      Box  : constant String := "width='10' height='10'";
      Half : constant String := "<clipPath id='c'><rect width='5' height='10'/></clipPath>";
   begin
      Section ("pixels");
      Expect ("<rect " & Box & " fill='red' style='fill: #0f0 !important'/>", 5, 5, Green,
              "style wins over an attribute");
      Expect (Half & "<rect " & Box & " fill='#0f0' clip-path='url(#c)'/>", 2, 5, Green, "inside a clip");
      Expect (Half & "<rect " & Box & " fill='#0f0' clip-path='url(#c)'/>", 7, 5, Clear, "outside a clip");
      Expect (Half & "<rect " & Box & " fill='#0f0' clip-path='url(#none)'/>", 7, 5, Green,
              "a clip-path naming nothing does not clip");
      Expect ("<clipPath id='c'/><rect " & Box & " clip-path='url(#c)'/>", 5, 5, Clear,
              "an empty clipPath clips everything");
      Expect ("<clipPath id='c' clipPathUnits='objectBoundingBox'><rect width='.5' height='1'/></clipPath>"
              & "<rect x='4' width='6' height='10' fill='#0f0' clip-path='url(#c)'/>", 8, 5, Clear,
              "a clip in the box's units");
      Expect ("<g opacity='.5'><rect " & Box & " fill='red'/><rect " & Box & " fill='#0f0'/></g>", 5, 5,
              16#8000_FF00#, "a group fades as one");
      Expect ("<symbol id='s' viewBox='0 0 2 2'><rect width='1' height='2' fill='#0f0'/></symbol>"
              & "<use href='#s' " & Box & "/>", 2, 5, Green, "a symbol scales to its use");
      Expect ("<defs><rect id='r' " & Box & "/></defs><use href='#r' fill='#0f0'/>", 5, 5, Green,
              "an instance inherits from its use");
      Expect ("<linearGradient id='a'><stop stop-color='#0f0'/></linearGradient>"
              & "<radialGradient id='b' href='#a'/><rect " & Box & " fill='url(#b)'/>", 5, 5, Green,
              "stops through href, of the other kind too");
      Expect ("<radialGradient id='g' r='0'><stop stop-color='red'/><stop offset='1' stop-color='#0f0'/>"
              & "</radialGradient><rect " & Box & " fill='url(#g)'/>", 5, 5, Green,
              "a radial gradient without a radius is its last stop");
      Expect ("<symbol id='s' x='5'><rect " & Box & " fill='#0f0'/></symbol><use href='#s'/>", 2, 5, Clear,
              "a symbol's own x");
      Expect ("<rect " & Box & " fill='url(#none) #0f0'/>", 5, 5, Green, "a missing server's fallback");
      Expect ("<image x='5' width='5' height='10' preserveAspectRatio='none' "
              & "href='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNg"
              & "+M8AAAICAQB7CYF4AAAAAElFTkSuQmCC'/>",
              7, 5, Green, "an embedded picture");
      Expect ("<g id='g'><use href='#g'/><rect " & Box & " fill='#0f0'/></g>", 5, 5, Green,
              "a use of what holds it draws nothing");
      Expect (Half & "<use href='#c' fill='red'/>", 2, 5, Clear, "a use of a clipPath draws nothing");
      Expect ("<clipPath id='c' display='none'><rect " & Box & "/></clipPath><rect " & Box
              & " fill='#0f0' clip-path='url(#c)'/>", 5, 5, Green, "display is not for a clipPath");
      Expect ("<clipPath id='c' clipPathUnits='objectBoundingBox'><rect width='50%' height='1'/></clipPath>"
              & "<g clip-path='url(#c)'><rect width='8' height='10' fill='#0f0'/>"
              & "<rect visibility='hidden' " & Box & "/></g>", 4, 5, Green,
              "a hidden shape counts in the clip's box, percentages are of it");
      Expect ("<g font-size='2'><g font-size='2em'><rect width='2em' height='10' fill='#0f0'/></g></g>",
              7, 5, Green, "em of a font size in em");
      Expect ("<rect id='a' " & Box & " fill='#0f0'/><rect id='a' width='1' height='1'/>"
              & "<use href='#a'/>", 5, 5, Green, "the first of an id twice");
   end Test_Pixels;

   --  Groups that double what they hold: the work is bounded, not the time
   --  this takes measured.
   procedure Test_Work_Bound is
      Text : Unbounded_String := To_Unbounded_String ("<defs><g id='g0'><x/><x/></g>");
      Doc  : Document;
      Canvas : Recording_Canvases.Canvas;

      function Id (I : Natural) return String is
        ("g" & Ada.Strings.Fixed.Trim (I'Image, Ada.Strings.Left));
   begin
      Section ("work bound");
      for I in 1 .. 60 loop
         Append (Text, "<g id='" & Id (I) & "'><use href='#" & Id (I - 1) & "'/>"
                 & "<use href='#" & Id (I - 1) & "'/></g>");
      end loop;
      Append (Text, "</defs><use href='#g60'/><rect width='1' height='1'/>");
      Assert (Loads (Doc, "<svg width='10' height='10'>" & To_String (Text) & "</svg>"), "loads");
      Draw.Draw (Doc, Canvas, Identity);
      Assert (Canvas.Log = "", "past Max_Work nothing more is drawn");
      Free (Doc);
   end Test_Work_Bound;

begin
   Start_Suite ("SVG DOM Test");
   Test_Tree;
   Test_Edits_Draw;
   Test_Canvas;
   Test_Pixels;
   Test_Work_Bound;
   Finish;
end SVG_DOM_Test;
