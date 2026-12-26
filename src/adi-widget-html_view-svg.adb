--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Adi.Capped;
with Adi.CSS_Calc;
with Adi.CSS_Parser;
with GNAT.SHA256;
with Adi.Widget.Html_View.Cascade;     use Adi.Widget.Html_View.Cascade;
with Adi.Widget.Html_View.Images;      use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Markup;      use Adi.Widget.Html_View.Markup;

package body Adi.Widget.Html_View.SVG is

   package Fix renames Ada.Strings.Fixed;

   --  An svg's text as written for plutosvg: past Max_SVG_Text it is
   --  drawn from its source.
   package SVG_Texts is new Adi.Capped.Strings (Max_SVG_Text);

   --  An element open in the walk: its node, the children visited, its
   --  custom-property set, its font size in CSS px, and its computed
   --  opacity and display, which an `inherit` attribute of a child takes.
   type Frame is record
      Node    : Positive;
      Next    : Natural := 0;
      Customs : Natural := 0;
      Font_Px : Float := 0.0;
      Opacity : Opacity_Value := Opacity_Opaque;
      Display : Display_Value := Inline;
   end record;

   package Frame_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Frame);

   ---------------------------------------------------------------------------
   --  Names
   ---------------------------------------------------------------------------

   --  The SVG 2 presentation attributes of the properties the view has
   --  that drawing reads.
   function Is_Presentation (Name : String) return Boolean is
     (Name in "fill" | "stroke" | "stroke-width" | "fill-opacity" | "stroke-opacity"
            | "fill-rule" | "stroke-linecap" | "stroke-linejoin" | "stroke-dasharray"
            | "stroke-dashoffset" | "stroke-miterlimit" | "opacity" | "color"
            | "display" | "visibility" | "font-size");

   --  The elements plutosvg reads; it passes over any other with all
   --  inside it, so those are not written. An `a` draws as a `g`.
   function Is_Read (Tag : String) return Boolean is
     (Tag in "a" | "circle" | "clipPath" | "defs" | "ellipse" | "g" | "image" | "line"
           | "linearGradient" | "path" | "polygon" | "polyline" | "radialGradient"
           | "rect" | "stop" | "svg" | "symbol" | "use");

   --  Those display applies to (SVG 2 13.1): the rest are drawn only
   --  through a reference, whatever their display.
   function Is_Rendered (Tag : String) return Boolean is
     (Tag in "a" | "circle" | "ellipse" | "g" | "image" | "line" | "path" | "polygon"
           | "polyline" | "rect" | "svg" | "use");

   --  Those whose display: contents draws their content (CSS Display 3,
   --  appendix B); on the rest it is display: none.
   function Is_Container (Tag : String) return Boolean is
     (Tag in "a" | "g" | "svg" | "use");

   --  The attributes plutosvg reads that the cascade does not give:
   --  geometry, references, gradient stops and clipping, written as the
   --  element has them.
   function Is_Kept (Name : String) return Boolean is
     (Name in "clip-path" | "clip-rule" | "clipPathUnits" | "cx" | "cy" | "d" | "fx" | "fy"
            | "gradientTransform" | "gradientUnits" | "height" | "href" | "id" | "offset"
            | "points" | "preserveAspectRatio" | "r" | "rx" | "ry" | "spreadMethod"
            | "stop-color" | "stop-opacity" | "transform" | "viewBox" | "width" | "x"
            | "x1" | "x2" | "xlink:href" | "y" | "y1" | "y2");

   --  The properties plutosvg reads in a style attribute that the view
   --  does not cascade: written as attributes after the element's own,
   --  which plutosvg reads in their place.
   function Is_Style_Kept (Name : String) return Boolean is
     (Name in "stop-color" | "stop-opacity" | "clip-path" | "clip-rule");

   --  The name an element is written by.
   function Written_Name (Tag : String) return String is
     (if Tag = "a" then "g" else Tag);

   ---------------------------------------------------------------------------
   --  Attributes as the parser keeps an SVG element's: each ` name="value"`,
   --  the value escaped (&amp; &quot; &lt; &gt; &#9; &#10; &#13;).
   ---------------------------------------------------------------------------

   procedure Each_Attribute
     (Raw     : String;
      Process : not null access procedure (Name, Value : String))
   is
      I : Natural := Raw'First;
   begin
      while I < Raw'Last and then Raw (I) = ' ' loop
         declare
            Name_First : constant Positive := I + 1;
            --  A name is never empty, and may start with `=`.
            Eq         : Natural := Name_First + 1;
            Close      : Natural;
         begin
            while Eq <= Raw'Last and then Raw (Eq) /= '=' loop
               Eq := Eq + 1;
            end loop;
            exit when Eq >= Raw'Last or else Raw (Eq + 1) /= '"';
            Close := Eq + 2;
            while Close <= Raw'Last and then Raw (Close) /= '"' loop
               Close := Close + 1;
            end loop;
            exit when Close > Raw'Last;
            Process (Raw (Name_First .. Eq - 1), Raw (Eq + 2 .. Close - 1));
            I := Close + 1;
         end;
      end loop;
   end Each_Attribute;

   --  A value as the parser keeps it, its references decoded.
   function Unescaped (Value : String) return String is
      Result : Unbounded_String;
      I      : Natural := Value'First;

      function At_Ref (Ref : String) return Boolean is
        (I + Ref'Length - 1 <= Value'Last and then Value (I .. I + Ref'Length - 1) = Ref);

      procedure Take (Ref : String; C : Character) is
      begin
         Append (Result, C);
         I := I + Ref'Length;
      end Take;
   begin
      if Fix.Index (Value, "&") = 0 then
         return Value;
      end if;
      while I <= Value'Last loop
         if Value (I) /= '&' then
            Append (Result, Value (I));
            I := I + 1;
         elsif At_Ref ("&amp;") then
            Take ("&amp;", '&');
         elsif At_Ref ("&quot;") then
            Take ("&quot;", '"');
         elsif At_Ref ("&lt;") then
            Take ("&lt;", '<');
         elsif At_Ref ("&gt;") then
            Take ("&gt;", '>');
         elsif At_Ref ("&#9;") then
            Take ("&#9;", ASCII.HT);
         elsif At_Ref ("&#10;") then
            Take ("&#10;", ASCII.LF);
         elsif At_Ref ("&#13;") then
            Take ("&#13;", ASCII.CR);
         else
            Append (Result, '&');
            I := I + 1;
         end if;
      end loop;
      return To_String (Result);
   end Unescaped;

   --  A style attribute's declarations: each name, ASCII lower case, and
   --  value, trimmed and without its !important, split at semicolons
   --  outside strings and parentheses.
   procedure Each_Declaration
     (Text    : String;
      Process : not null access procedure (Name, Value : String))
   is
      First : Positive := Text'First;
      Depth : Natural := 0;
      Quote : Character := ' ';

      procedure Declaration (D : String) is
         Colon : constant Natural := Fix.Index (D, ":");
      begin
         if Colon = 0 then
            return;
         end if;
         declare
            Value : constant String := Trimmed (D (Colon + 1 .. D'Last));
            Bang  : constant Natural := Fix.Index (Value, "!", Going => Ada.Strings.Backward);
         begin
            if Bang > 0 and then Lower (Trimmed (Value (Bang + 1 .. Value'Last))) = "important" then
               Process (Lower (Trimmed (D (D'First .. Colon - 1))), Trimmed (Value (Value'First .. Bang - 1)));
            else
               Process (Lower (Trimmed (D (D'First .. Colon - 1))), Value);
            end if;
         end;
      end Declaration;
   begin
      for K in Text'Range loop
         if Quote /= ' ' then
            if Text (K) = Quote then
               Quote := ' ';
            end if;
         elsif Text (K) in '"' | ''' then
            Quote := Text (K);
         elsif Text (K) = '(' then
            Depth := Depth + 1;
         elsif Text (K) = ')' and then Depth > 0 then
            Depth := Depth - 1;
         elsif Text (K) = ';' and then Depth = 0 then
            Declaration (Text (First .. K - 1));
            First := K + 1;
         end if;
      end loop;
      if First <= Text'Last then
         Declaration (Text (First .. Text'Last));
      end if;
   end Each_Declaration;

   ---------------------------------------------------------------------------
   --  Presentation attributes
   ---------------------------------------------------------------------------

   procedure Add_Presentation_Hints
     (Self           : in out Html_View;
      Element        : Positive;
      Parent_Opacity : Opacity_Value;
      Parent_Display : Display_Value;
      Hints          : in out Rule_Slots;
      Sizes          : Boolean := False)
   is
      R   : Rule_Slots;
      Any : Boolean := False;

      procedure Take (Name, Value : String) is
         Size : constant Boolean := Sizes and then Name in "width" | "height";
      begin
         if not Is_Presentation (Name) and then not Size then
            return;
         end if;
         declare
            V : constant String := Trimmed (Unescaped (Value));
         begin
            --  Presentation attributes are values, not declarations: no
            --  !important, and var() is CSS's alone.
            if V'Length = 0 or else Fix.Index (V, "!") > 0
              or else Fix.Index (Lower (V), "var(") > 0
            then
               return;
            end if;
            --  inherit takes the parent's value; no hint at all is that
            --  for an inherited property, but not for these two.
            if Lower (V) = "inherit" and then Name in "opacity" | "display" then
               if Name = "opacity" then
                  Apply_Property (R, Prop_Opacity, Intern (Parent_Opacity));
               else
                  Apply_Property (R, Prop_Display, Intern (Parent_Display));
               end if;
               Any := True;
               return;
            end if;
            declare
               Got : constant Rule_Slots := Adi.CSS_Parser.Declaration_Slots (Name, V);
            begin
               if Lower (V) in "inherit" | "unset"
                 and then (for some P in CSS_Property =>
                             Document_Inherited_Properties (P)
                             and then State_Of (Got, P) /= Absent)
               then
                  return;
               end if;
               --  A number is a length in px, as SVG reads lengths.
               if ((Name = "font-size" and then State_Of (Got, Prop_Font_Size) = Absent)
                   or else (Size and then State_Of (Got, (if Name = "width" then Prop_Width
                                                         else Prop_Height)) = Absent))
                 and then V (V'Last) in '0' .. '9' | '.'
               then
                  Merge_Into (R, Adi.CSS_Parser.Declaration_Slots
                                   (Name, To_String (To_Unbounded_String (V) & "px")));
               else
                  Merge_Into (R, Got);
               end if;
               Any := True;
            end;
         end;
      end Take;
   begin
      Each_Attribute (To_String (Self.Doc.Nodes.Constant_Reference (Element).Attrs.Raw_Attrs), Take'Access);
      if Any then
         Merge_Into (Hints, R);
      end if;
   end Add_Presentation_Hints;

   procedure Add_Outer_Presentation_Hints
     (Self    : in out Html_View;
      Element : Positive;
      Hints   : in out Rule_Slots)
   is
      Parent : constant Natural := Self.Doc.Nodes.Constant_Reference (Element).Parent;
      Valid  : constant Boolean :=
        Parent /= 0 and then Parent <= Natural (Self.Doc.Cascades.Length)
        and then Self.Doc.Cascades (Parent).Valid;
   begin
      if Valid then
         Add_Presentation_Hints
           (Self, Element, Cascaded_Opacity (Self, Parent), Cascaded_Display (Self, Parent), Hints,
            Sizes => True);
      else
         Add_Presentation_Hints (Self, Element, Opacity_Opaque, Inline, Hints, Sizes => True);
      end if;
   end Add_Outer_Presentation_Hints;

   ---------------------------------------------------------------------------
   --  Values as plutosvg reads them
   ---------------------------------------------------------------------------

   --  V in decimal, to millionths, without trailing zeros.
   function Number_Text (V : Float) return String is
      Clamped : constant Float :=
        (if not V'Valid then 0.0 else Float'Max (-1.0E9, Float'Min (1.0E9, V)));
      Scaled  : constant Long_Long_Integer := Long_Long_Integer (Long_Float (Clamped) * 1.0E6);
      Whole   : Long_Long_Integer := abs Scaled / 1_000_000;
      Part    : Long_Long_Integer := abs Scaled mod 1_000_000;
      Places  : Natural := 6;
      --  Written from the end: sign, ten digits, point, six.
      Text    : String (1 .. 18);
      First   : Positive := Text'Last + 1;

      procedure Put (C : Character) is
      begin
         First := First - 1;
         Text (First) := C;
      end Put;
   begin
      while Places > 0 and then Part mod 10 = 0 loop
         Part := Part / 10;
         Places := Places - 1;
      end loop;
      for K in 1 .. Places loop
         Put (Character'Val (Character'Pos ('0') + Natural (Part mod 10)));
         Part := Part / 10;
      end loop;
      if Places > 0 then
         Put ('.');
      end if;
      loop
         Put (Character'Val (Character'Pos ('0') + Natural (Whole mod 10)));
         Whole := Whole / 10;
         exit when Whole = 0;
      end loop;
      if Scaled < 0 then
         Put ('-');
      end if;
      return Text (First .. Text'Last);
   end Number_Text;

   --  A colour as #rrggbb, or #rrggbbaa when not opaque; currentColor as
   --  itself.
   function Color_Text (C : Color_Value) return String is
      Hex     : constant String := "0123456789abcdef";
      Text    : String (1 .. 9) := "#00000000";
      R, G, B : Natural;
      A       : Float;
      Alpha   : Natural;

      procedure Byte (At_K : Positive; V : Natural) is
      begin
         Text (At_K) := Hex (Natural'Min (V, 255) / 16 + 1);
         Text (At_K + 1) := Hex (Natural'Min (V, 255) mod 16 + 1);
      end Byte;
   begin
      if C.Kind = Named and then C.Name in Current_Color | Inherit then
         return "currentColor";
      end if;
      Normalize_Color (C, R, G, B, A);
      Alpha := Natural (Float'Max (0.0, Float'Min (1.0, A)) * 255.0);
      Byte (2, R);
      Byte (4, G);
      Byte (6, B);
      Byte (8, Alpha);
      return Text (1 .. (if Alpha = 255 then 7 else 9));
   end Color_Text;

   --  A reference plutosvg can follow: a fragment, read to its `)`.
   function Is_Local_Reference (Ref : String) return Boolean is
     (Ref'Length >= 2 and then Ref (Ref'First) = '#'
      and then (for all C of Ref (Ref'First + 1 .. Ref'Last) =>
                  C not in ')' | '"' | ''' | '<' | '>' | ' ' | ASCII.NUL .. ASCII.US | ASCII.DEL));

   function Rule_Text (V : Fill_Rule_Value) return String is
     (case V is when Fill_Nonzero => "nonzero", when Fill_Evenodd => "evenodd");

   function Cap_Text (V : Stroke_Linecap_Value) return String is
     (case V is when Cap_Butt => "butt", when Cap_Round => "round", when Cap_Square => "square");

   function Join_Text (V : Stroke_Linejoin_Value) return String is
     (case V is when Join_Miter => "miter", when Join_Round => "round", when Join_Bevel => "bevel");

   function Visibility_Text (V : Visibility_Value) return String is
     (case V is
         when Visibility_Visible  => "visible",
         when Visibility_Hidden   => "hidden",
         when Visibility_Collapse => "collapse");

   ---------------------------------------------------------------------------
   --  Writing an svg
   ---------------------------------------------------------------------------

   --  Root, an outermost svg styled Style, written into D from its nodes:
   --  each element plutosvg reads, its attributes but those the cascade
   --  gives, then the painting properties its cascade specifies, computed;
   --  the root's computed values where they are not the initial ones.
   procedure Write_Drawing
     (Self    : in out Html_View;
      Root    : Positive;
      Style   : Resolved_Style;
      Lengths : SVG_Lengths;
      Source  : String;
      D       : out SVG_Drawing)
   is
      Text  : SVG_Texts.Capped_String;
      --  What the view may still keep of texts.
      Room  : constant Natural :=
        Max_SVG_Text_Total - Natural'Min (Max_SVG_Text_Total, Self.Doc.SVG_Text_Bytes);
      Over  : Boolean := False;
      Stack : Frame_Vectors.Vector;
      --  Some element has an id, and so may be referenced; some
      --  attribute is XLink's.
      Has_Ids, Has_XLink : Boolean := False;

      procedure Put (S : String) is
      begin
         if not Over and then (S'Length > Room - Text.Length or else not Text.Append (S)) then
            Over := True;
         end if;
      end Put;

      --  ` name="`, and the closing quote.
      procedure Open (Name : String) is
      begin
         Put (" ");
         Put (Name);
         Put ("=""");
      end Open;

      procedure Close is
      begin
         Put ("""");
      end Close;

      --  ` name="value"`. plutosvg reads a value as written, to its
      --  closing quote, references and all: quotes are escaped, and angle
      --  brackets, which no value it reads holds but an id or a href
      --  may, so that the text stays well formed.
      procedure Put_Attribute (Name, Value : String) is
         First : Positive := Value'First;
      begin
         Open (Name);
         for K in Value'Range loop
            if Value (K) in '"' | '<' | '>' then
               if K > First then
                  Put (Value (First .. K - 1));
               end if;
               Put ((case Value (K) is when '"' => "&quot;", when '<' => "&lt;", when others => "&gt;"));
               First := K + 1;
            end if;
         end loop;
         if First <= Value'Last then
            Put (Value (First .. Value'Last));
         end if;
         Close;
      end Put_Attribute;

      --  L in user units, which are CSS px: a percentage, of nothing here,
      --  is zero.
      function User_Units (L : Length_Value; Font_Px : Float) return Float is
      begin
         case L.Unit is
            when Px | Dip | Pix =>
               return L.Amount;
            when Em =>
               D.Reads_Font := True;
               return L.Amount * Font_Px;
            when Root_Em =>
               D.Reads_Font := True;
               return L.Amount * Lengths.Root_Font_Px;
            when Vw =>
               D.Reads_Viewport := True;
               return L.Amount / 100.0 * Lengths.View_W;
            when Vh =>
               D.Reads_Viewport := True;
               return L.Amount / 100.0 * Lengths.View_H;
            when Vmin =>
               D.Reads_Viewport := True;
               return L.Amount / 100.0 * Float'Min (Lengths.View_W, Lengths.View_H);
            when Vmax =>
               D.Reads_Viewport := True;
               return L.Amount / 100.0 * Float'Max (Lengths.View_W, Lengths.View_H);
            when Pct =>
               return 0.0;
            when Calc =>
               declare
                  function Leaf (P : Length_Value) return Float is (User_Units (P, Font_Px));
               begin
                  return Adi.CSS_Calc.Evaluate (L, Leaf'Access);
               end;
         end case;
      end User_Units;

      procedure Put_Number (Name : String; V : Float) is
      begin
         Open (Name);
         Put (Number_Text (V));
         Close;
      end Put_Number;

      procedure Put_Color (Name : String; C : Color_Value) is
      begin
         Open (Name);
         Put (Color_Text (C));
         Close;
      end Put_Color;

      --  A length as plutosvg reads it: a percentage as written, which it
      --  takes of the viewport (its diagonal for stroke lengths) as SVG
      --  does; anything else in user units.
      procedure Put_Length_Value (L : Length_Value; Font_Px : Float) is
      begin
         if L.Unit = Pct then
            Put (Number_Text (L.Amount));
            Put ("%");
         else
            Put (Number_Text (User_Units (L, Font_Px)));
         end if;
      end Put_Length_Value;

      procedure Put_Length (Name : String; L : Length_Value; Font_Px : Float) is
      begin
         Open (Name);
         Put_Length_Value (L, Font_Px);
         Close;
      end Put_Length;

      --  A dash list: none for none and for one all zero; an odd count
      --  repeated, as SVG reads it.
      procedure Put_Dashes (Id : Dash_Array_Id; Font_Px : Float) is
         Count : constant Natural := Dash_Count (Id);
      begin
         Open ("stroke-dasharray");
         if Count = 0 or else (for all K in 1 .. Count => Dash_At (Id, K).Amount = 0.0) then
            Put ("none");
         else
            for K in 1 .. (if Count mod 2 = 1 then 2 * Count else Count) loop
               if K > 1 then
                  Put (",");
               end if;
               Put_Length_Value (Dash_At (Id, (K - 1) mod Count + 1), Font_Px);
            end loop;
         end if;
         Close;
      end Put_Dashes;

      --  A computed paint as drawn: context-fill and context-stroke as
      --  none; a url() to another file, which is not fetched, as its
      --  fallback colour, else none. A url() without a colour names no
      --  fallback: plutosvg paints nothing where it names no gradient.
      procedure Put_Paint (Name : String; Id : Paint_Id) is
         V : constant Paint_Value := Paint_Of (Used_Paint (Id));
      begin
         Open (Name);
         case V.Kind is
            when Paint_None | Paint_Context_Fill | Paint_Context_Stroke =>
               Put ("none");
            when Paint_Color =>
               Put (Color_Text (V.Color));
            when Paint_URL =>
               declare
                  Ref : constant String := Text_Of (V.Reference);
               begin
                  if Is_Local_Reference (Ref) then
                     Put ("url(");
                     Put (Ref);
                     Put (")");
                     if V.Fallback = Fallback_Color then
                        Put (" ");
                        Put (Color_Text (V.Fallback_Color));
                     end if;
                  elsif V.Fallback = Fallback_Color then
                     Put (Color_Text (V.Fallback_Color));
                  else
                     Put ("none");
                  end if;
               end;
         end case;
         Close;
      end Put_Paint;

      --  An element's font size in CSS px, its parent's Parent_Px.
      function Font_Of (R : Rule_Slots; Parent_Px : Float) return Float is
      begin
         if State_Of (R, Prop_Font_Size) = Absent then
            return Parent_Px;
         end if;
         declare
            L : constant Length_Value :=
              (if State_Of (R, Prop_Font_Size) = Valued then Length_Of (Value_Of (R, Prop_Font_Size))
               else Opt_Font_Size.Get_Default);
         begin
            case L.Unit is
               when Pct =>
                  return Parent_Px * L.Amount / 100.0;
               when Em =>
                  return Parent_Px * L.Amount;
               when others =>
                  return User_Units (L, Parent_Px);
            end case;
         end;
      end Font_Of;

      --  E's attributes plutosvg reads that the cascade does not give,
      --  and the properties of that kind in its style attribute.
      procedure Put_Kept (E : Positive) is
         --  href is written last: plutosvg reads the last of href and
         --  xlink:href, and SVG 2 has href win.
         procedure Keep (Name, Value : String) is
         begin
            if Is_Kept (Name) and then Name /= "href" then
               Put_Attribute (Name, Unescaped (Value));
            end if;
         end Keep;

         procedure Keep_Href (Name, Value : String) is
         begin
            if Name = "href" then
               Put_Attribute (Name, Unescaped (Value));
            end if;
         end Keep_Href;

         procedure Keep_Declared (Name, Value : String) is
         begin
            if Is_Style_Kept (Name) and then Value'Length > 0 then
               Put_Attribute (Name, Value);
            end if;
         end Keep_Declared;

         Attrs : Element_Attributes renames Self.Doc.Nodes.Constant_Reference (E).Attrs;
      begin
         Each_Attribute (To_String (Attrs.Raw_Attrs), Keep'Access);
         Each_Attribute (To_String (Attrs.Raw_Attrs), Keep_Href'Access);
         if Length (Attrs.Style_Attr) > 0 then
            Each_Declaration (To_String (Attrs.Style_Attr), Keep_Declared'Access);
         end if;
      end Put_Kept;

      --  The root's computed painting values that are not the initial
      --  ones, which plutosvg starts from; its colour is the currentColor
      --  it is drawn with, and its opacity the view's to apply.
      procedure Put_Root_Values is
         S : Resolved_Style renames Style;
      begin
         if S.Fill /= Default_Fill then
            Put_Paint ("fill", S.Fill);
         end if;
         if S.Stroke /= Default_Stroke then
            Put_Paint ("stroke", S.Stroke);
         end if;
         if S.Stroke_Width /= Default_Stroke_Width then
            Put_Length ("stroke-width", S.Stroke_Width, Lengths.Font_Px);
         end if;
         if S.Fill_Opacity /= Default_Paint_Opacity then
            Put_Number ("fill-opacity", Float (S.Fill_Opacity));
         end if;
         if S.Stroke_Opacity /= Default_Paint_Opacity then
            Put_Number ("stroke-opacity", Float (S.Stroke_Opacity));
         end if;
         if S.Fill_Rule /= Default_Fill_Rule then
            Put_Attribute ("fill-rule", Rule_Text (S.Fill_Rule));
         end if;
         if S.Stroke_Linecap /= Default_Stroke_Linecap then
            Put_Attribute ("stroke-linecap", Cap_Text (S.Stroke_Linecap));
         end if;
         if S.Stroke_Linejoin /= Default_Stroke_Linejoin then
            Put_Attribute ("stroke-linejoin", Join_Text (S.Stroke_Linejoin));
         end if;
         if S.Stroke_Dasharray /= Default_Stroke_Dasharray then
            Put_Dashes (S.Stroke_Dasharray, Lengths.Font_Px);
         end if;
         if S.Stroke_Dashoffset /= Default_Stroke_Dashoffset then
            Put_Length ("stroke-dashoffset", S.Stroke_Dashoffset, Lengths.Font_Px);
         end if;
         if S.Stroke_Miterlimit /= Default_Stroke_Miterlimit then
            Put_Number ("stroke-miterlimit", Float (S.Stroke_Miterlimit));
         end if;
         if S.Visibility /= Visibility_Visible then
            Put_Attribute ("visibility", Visibility_Text (S.Visibility));
         end if;
      end Put_Root_Values;

      --  The painting properties R specifies, computed. Whatever it
      --  leaves unspecified plutosvg inherits, from the element's parent
      --  or, in an instance, from the `use` (SVG 2 5.6.3).
      procedure Put_Values (R : Rule_Slots; Font_Px : Float) is
         function Named (P : CSS_Property) return Boolean is (State_Of (R, P) /= Absent);
         function Given (P : CSS_Property) return Boolean is (State_Of (R, P) = Valued);
         function V (P : CSS_Property) return Value_Ref is (Value_Of (R, P));
      begin
         if Named (Prop_Fill) then
            Put_Paint ("fill", (if Given (Prop_Fill) then Paint_Id_Of (V (Prop_Fill))
                                else Opt_Fill.Get_Default));
         end if;
         if Named (Prop_Stroke) then
            Put_Paint ("stroke", (if Given (Prop_Stroke) then Paint_Id_Of (V (Prop_Stroke))
                                  else Opt_Stroke.Get_Default));
         end if;
         if Named (Prop_Stroke_Width) then
            Put_Length ("stroke-width",
                        (if Given (Prop_Stroke_Width) then Length_Of (V (Prop_Stroke_Width))
                         else Opt_Stroke_Width.Get_Default), Font_Px);
         end if;
         if Named (Prop_Fill_Opacity) then
            Put_Number ("fill-opacity",
                        Float (if Given (Prop_Fill_Opacity) then Opacity_Of (V (Prop_Fill_Opacity))
                               else Opt_Fill_Opacity.Get_Default));
         end if;
         if Named (Prop_Stroke_Opacity) then
            Put_Number ("stroke-opacity",
                        Float (if Given (Prop_Stroke_Opacity) then Opacity_Of (V (Prop_Stroke_Opacity))
                               else Opt_Stroke_Opacity.Get_Default));
         end if;
         if Named (Prop_Fill_Rule) then
            Put_Attribute ("fill-rule",
                           Rule_Text (if Given (Prop_Fill_Rule) then Fill_Rule_Of (V (Prop_Fill_Rule))
                                      else Opt_Fill_Rule.Get_Default));
         end if;
         if Named (Prop_Stroke_Linecap) then
            Put_Attribute ("stroke-linecap",
                           Cap_Text (if Given (Prop_Stroke_Linecap)
                                     then Stroke_Linecap_Of (V (Prop_Stroke_Linecap))
                                     else Opt_Stroke_Linecap.Get_Default));
         end if;
         if Named (Prop_Stroke_Linejoin) then
            Put_Attribute ("stroke-linejoin",
                           Join_Text (if Given (Prop_Stroke_Linejoin)
                                      then Stroke_Linejoin_Of (V (Prop_Stroke_Linejoin))
                                      else Opt_Stroke_Linejoin.Get_Default));
         end if;
         if Named (Prop_Stroke_Dasharray) then
            Put_Dashes ((if Given (Prop_Stroke_Dasharray) then Dash_Array_Of (V (Prop_Stroke_Dasharray))
                         else Opt_Stroke_Dasharray.Get_Default), Font_Px);
         end if;
         if Named (Prop_Stroke_Dashoffset) then
            Put_Length ("stroke-dashoffset",
                        (if Given (Prop_Stroke_Dashoffset) then Length_Of (V (Prop_Stroke_Dashoffset))
                         else Opt_Stroke_Dashoffset.Get_Default), Font_Px);
         end if;
         if Named (Prop_Stroke_Miterlimit) then
            Put_Number ("stroke-miterlimit",
                        Float (if Given (Prop_Stroke_Miterlimit)
                               then Miter_Limit_Of (V (Prop_Stroke_Miterlimit))
                               else Opt_Stroke_Miterlimit.Get_Default));
         end if;
         if Named (Prop_Visibility) then
            Put_Attribute ("visibility",
                           Visibility_Text (if Given (Prop_Visibility) then Visibility_Of (V (Prop_Visibility))
                                            else Opt_Visibility.Get_Default));
         end if;
         --  color: initial is black; inherit and currentColor leave it
         --  inherited.
         if State_Of (R, Prop_Color) = Cleared then
            Put_Attribute ("color", "#000000");
         elsif Given (Prop_Color) then
            declare
               Color : constant Color_Value := Color_Of (V (Prop_Color));
            begin
               if not (Color.Kind = Named and then Color.Name in Current_Color | Inherit) then
                  Put_Color ("color", Color);
               end if;
            end;
         end if;
         --  Opacity is the element's alone: plutosvg applies it to it and
         --  all inside it.
         if Given (Prop_Opacity) and then Opacity_Of (V (Prop_Opacity)) /= Opacity_Opaque then
            Put_Number ("opacity", Float (Opacity_Of (V (Prop_Opacity))));
         end if;
      end Put_Values;

      --  Child, an element of the frame at the top of the stack: written
      --  with its values and opened, unless it is display: none and no
      --  reference can reach into it.
      procedure Visit (Child : Positive)
      with No_Inline
      is
         Parent  : constant Frame := Stack.Last_Element;
         Tag     : constant String := To_String (Self.Doc.Nodes.Constant_Reference (Child).Tag_Name);
         Rules   : Rule_Slots;
         Customs : Natural;
         Shown   : Display_Value;
         Hidden  : Boolean;
         Font_Px : Float;
      begin
         SVG_Content_Cascade (Self, Child, Parent.Customs, Parent.Opacity, Parent.Display, Rules, Customs);
         Shown :=
           (if State_Of (Rules, Prop_Display) = Valued then Display_Of (Value_Of (Rules, Prop_Display))
            else Opt_Display.Get_Default);
         Hidden :=
           Is_Rendered (Tag)
           and then (Shown = Display_None
                     or else (Shown = Display_Contents and then not Is_Container (Tag)));
         --  An element display: none is kept, as plutosvg's own
         --  display="none", where a reference may reach what is inside.
         if Hidden and then not Has_Ids then
            return;
         end if;
         Font_Px := Font_Of (Rules, Parent.Font_Px);
         Put ("<");
         Put (Written_Name (Tag));
         Put_Kept (Child);
         Put_Values (Rules, Font_Px);
         if Hidden then
            Put_Attribute ("display", "none");
         end if;
         if Self.Doc.Nodes.Constant_Reference (Child).Children.Is_Empty then
            Put ("/>");
         else
            Put (">");
            Stack.Append (Frame'(Node => Child, Next => 0, Customs => Customs, Font_Px => Font_Px,
                                 Opacity =>
                                   (if State_Of (Rules, Prop_Opacity) = Valued
                                    then Opacity_Of (Value_Of (Rules, Prop_Opacity))
                                    else Opt_Opacity.Get_Default),
                                 Display => Shown));
         end if;
      end Visit;

      Last : Positive := Root;
   begin
      D := (others => <>);
      D.Font_Px := Lengths.Font_Px;
      D.Root_Font_Px := Lengths.Root_Font_Px;
      D.View_W := Lengths.View_W;
      D.View_H := Lengths.View_H;
      D.Source_Digest := To_Unbounded_String (GNAT.SHA256.Digest (Source));
      D.Source_Draws := not Draws_Nothing (Source);
      --  Nothing to write where the source draws nothing, nor room for it.
      if not D.Source_Draws or else Room = 0 then
         return;
      end if;
      Ensure_Cascade (Self, Root);

      --  An element's descendants follow it among the nodes, its last
      --  child's last.
      loop
         declare
            N : Node renames Self.Doc.Nodes.Constant_Reference (Last).Element.all;
         begin
            exit when N.Kind /= Element_Node or else N.Children.Is_Empty
              or else N.Children.Last_Element = 0;
            Last := N.Children.Last_Element;
         end;
      end loop;
      for K in Root .. Last loop
         declare
            N : Node renames Self.Doc.Nodes.Constant_Reference (K).Element.all;
         begin
            if N.Kind = Element_Node and then N.Namespace = SVG_Namespace then
               Has_Ids := Has_Ids or else Length (N.Attrs.Id_Attr) > 0;
               Has_XLink := Has_XLink or else Index (N.Attrs.Raw_Attrs, " xlink:") > 0;
            end if;
         end;
      end loop;

      Put ("<svg xmlns=""http://www.w3.org/2000/svg""");
      if Has_XLink then
         Put (" xmlns:xlink=""http://www.w3.org/1999/xlink""");
      end if;
      Put_Kept (Root);
      Put_Root_Values;
      Put (">");
      Stack.Append (Frame'(Node => Root, Next => 0, Customs => Self.Doc.Cascades (Root).Customs,
                     Font_Px => Lengths.Font_Px,
                     Opacity => Cascaded_Opacity (Self, Root),
                     Display => Style.Display));

      while not Stack.Is_Empty and then not Over loop
         declare
            Top   : constant Frame := Stack.Last_Element;
            Child : Natural := 0;
            More  : Boolean;
         begin
            declare
               Kids : Node_Index_Vectors.Vector renames
                 Self.Doc.Nodes.Constant_Reference (Top.Node).Children;
            begin
               More := Top.Next < Natural (Kids.Length);
               if More then
                  Child := Kids (Kids.First_Index + Top.Next);
               end if;
            end;
            if More then
               Stack.Reference (Stack.Last_Index).Next := Top.Next + 1;
               if Child > 0 then
                  declare
                     N : Node renames Self.Doc.Nodes.Constant_Reference (Child).Element.all;
                  begin
                     if N.Kind = Element_Node and then N.Namespace = SVG_Namespace
                       and then Is_Read (To_String (N.Tag_Name))
                     then
                        Visit (Child);
                     end if;
                  end;
               end if;
            else
               Put ("</");
               Put (Written_Name (To_String (Self.Doc.Nodes.Constant_Reference (Top.Node).Tag_Name)));
               Put (">");
               Stack.Delete_Last;
            end if;
         end;
      end loop;

      D.Fits := not Over;
      if D.Fits then
         declare
            Written : constant String := Text.To_String;
         begin
            D.Text := To_Unbounded_String (Written);
            D.Text_Digest := To_Unbounded_String (GNAT.SHA256.Digest (Written));
            D.Added := Natural'Max (0, Written'Length - Source'Length);
         end;
      end if;
   end Write_Drawing;

   --  Whether Element's drawing holds for Lengths.
   function Is_Current
     (Self    : Html_View;
      Element : Positive;
      Lengths : SVG_Lengths) return Boolean
   is
      Position : constant SVG_Drawing_Maps.Cursor := Self.Doc.SVG_Drawings.Find (Element);
   begin
      if not SVG_Drawing_Maps.Has_Element (Position) then
         return False;
      end if;
      declare
         D : SVG_Drawing renames Self.Doc.SVG_Drawings.Constant_Reference (Position).Element.all;
      begin
         return not (D.Reads_Font
                     and then (D.Font_Px /= Lengths.Font_Px or else D.Root_Font_Px /= Lengths.Root_Font_Px))
           and then not (D.Reads_Viewport
                         and then (D.View_W /= Lengths.View_W or else D.View_H /= Lengths.View_H));
      end;
   end Is_Current;

   --  Element's drawing written again for Lengths and kept, its text
   --  counted in SVG_Text_Bytes in place of the one it replaces.
   procedure Rewrite
     (Self    : in out Html_View;
      Element : Positive;
      Style   : Resolved_Style;
      Lengths : SVG_Lengths)
   with No_Inline
   is
      D : SVG_Drawing;
   begin
      if Self.Doc.SVG_Drawings.Contains (Element) then
         Self.Doc.SVG_Text_Bytes :=
           Self.Doc.SVG_Text_Bytes - Length (Self.Doc.SVG_Drawings.Constant_Reference (Element).Text);
         Self.Doc.SVG_Drawings.Delete (Element);
      end if;
      Write_Drawing
        (Self, Element, Style, Lengths,
         To_String (Self.Doc.Nodes.Constant_Reference (Element).Attrs.Svg_Source_Attr), D);
      Self.Doc.SVG_Text_Bytes := Self.Doc.SVG_Text_Bytes + Length (D.Text);
      Self.Doc.SVG_Drawings.Insert (Element, D);
   end Rewrite;

   --  Text's image in Color, made under Key and owned by the view, which
   --  ends it when the cache goes.
   function Load
     (Self  : in out Html_View;
      Key   : String;
      Text  : String;
      Color : Color_8) return Adi.Image.Image_Handle
   is
      Own  : constant Adi.Image.Image_Owner :=
        Adi.Image.Load_SVG_From_String (Source => Text, Current_Color => Color);
      Made : constant Adi.Image.Image_Handle := Adi.Image.To_Handle (Own);
   begin
      if Adi.Image.Is_Owned (Own) then
         Add_Image (Self, Key, Made, Own);
      end if;
      return Made;
   end Load;

   function Inline_SVG_Image
     (Self    : in out Html_View;
      Element : Positive;
      Style   : Resolved_Style;
      Lengths : SVG_Lengths) return Adi.Image.Image_Handle
   is
      Source_Length : constant Natural :=
        Length (Self.Doc.Nodes.Constant_Reference (Element).Attrs.Svg_Source_Attr);
      Color : constant Color_8 := Current_Color_Of (Style);
      Img   : Adi.Image.Image_Handle := Adi.Image.Null_Image_Handle;
      Used  : Boolean := False;
   begin
      if Source_Length = 0 or else Source_Length > Max_Pass_SVG_Bytes then
         return Adi.Image.Null_Image_Handle;
      end if;
      if not Is_Current (Self, Element, Lengths) then
         Rewrite (Self, Element, Style, Lengths);
      end if;
      declare
         D : SVG_Drawing renames Self.Doc.SVG_Drawings.Constant_Reference (Element).Element.all;
         Fits       : constant Boolean := D.Fits;
         Added      : constant Natural := D.Added;
         Drawn_Key  : constant String := Inline_SVG_Key (To_String (D.Text_Digest), Color);
         Source_Key : constant String := Inline_SVG_Key (To_String (D.Source_Digest), Color);
      begin
         if not D.Source_Draws then
            return Adi.Image.Null_Image_Handle;
         end if;
         if Fits then
            Img := Lookup_Image (Self, Drawn_Key);
            Used := Img /= Adi.Image.Null_Image_Handle;
         end if;
         if not Used then
            if Self.Doc.SVG_Pass /= Self.Layout_Passes then
               Self.Doc.SVG_Pass := Self.Layout_Passes;
               Self.Doc.SVG_Parsed := 0;
               Self.Doc.SVG_Added := 0;
            end if;
            --  What drawing from the nodes adds is counted apart: it never
            --  keeps an svg, this one or a later one, from being drawn.
            Used := Fits and then Added <= Max_Pass_SVG_Added - Self.Doc.SVG_Added;
            if not Used then
               Img := Lookup_Image (Self, Source_Key);
            end if;
            if Img = Adi.Image.Null_Image_Handle
              and then Source_Length <= Max_Pass_SVG_Bytes - Self.Doc.SVG_Parsed
              and then May_Derive (Self)
            then
               Self.Doc.SVG_Parsed := Self.Doc.SVG_Parsed + Source_Length;
               if Used then
                  Self.Doc.SVG_Added := Self.Doc.SVG_Added + Added;
                  Img := Load (Self, Drawn_Key, To_String (D.Text), Color);
               else
                  Img := Load (Self, Source_Key,
                               To_String (Self.Doc.Nodes.Constant_Reference (Element).Attrs.Svg_Source_Attr),
                               Color);
               end if;
            end if;
         end if;
      end;
      Used := Used and then Img /= Adi.Image.Null_Image_Handle;
      declare
         D : SVG_Drawing renames Self.Doc.SVG_Drawings.Reference (Element).Element.all;
      begin
         D.Drawn := Used;
         D.Color := Color;
      end;
      return Img;
   end Inline_SVG_Image;

end Adi.Widget.Html_View.SVG;
