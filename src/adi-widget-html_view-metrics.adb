--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.CSS_Calc;
with Adi.SDL.TTF;

package body Adi.Widget.Html_View.Metrics is

   --  The place of a face among Doc's, added when new; 0 past them all.
   function Face_Of
     (Doc : in out Document_State; Attrs : Adi.Font.Font_Attributes; Shaping : Adi.Bidi.Shaping)
      return Natural
   with No_Inline;

   function Face_Of
     (Doc : in out Document_State; Attrs : Adi.Font.Font_Attributes; Shaping : Adi.Bidi.Shaping)
      return Natural
   is
      use type Adi.Font.Font_Attributes;
      use type Adi.Bidi.Shaping;
      Last : Natural renames Doc.Last_Measure_Face;
   begin
      if Last /= 0 and then Doc.Measure_Faces (Last).Attrs = Attrs
        and then Doc.Measure_Faces (Last).Shaping = Shaping
      then
         return Last;
      end if;
      for F in 1 .. Doc.Measure_Face_Count loop
         if Doc.Measure_Faces (F).Attrs = Attrs and then Doc.Measure_Faces (F).Shaping = Shaping then
            Last := F;
            return F;
         end if;
      end loop;
      if Doc.Measure_Face_Count = Max_Measure_Faces then
         return 0;
      end if;
      Doc.Measure_Face_Count := Doc.Measure_Face_Count + 1;
      Doc.Measure_Faces (Doc.Measure_Face_Count) := (Attrs, Shaping);
      Last := Doc.Measure_Face_Count;
      return Last;
   end Face_Of;

   function Since (Start : Adi.Clock.Time) return Duration is
     (Adi.Clock.To_Duration (Adi.Clock."-" (Adi.Clock.Now, Start)));

   function Default_Font_Px (Scale : Pixel_Type) return Pixel_Type is
     (Default_Root_Font_Size_Px * Pixel_Type'Max (0.01, Scale));

   function Html_Root_Font_Size_Px
     (Root_Font       : Length_Value;
      Scale           : Pixel_Type;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type
   is
      Base : constant Pixel_Type :=
        Length_To_Px
          (Root_Font,
           Container_Size  => Default_Root_Font_Size_Px,
           Font_Size       => Default_Root_Font_Size_Px,
           Root_Font_Size  => Default_Root_Font_Size_Px,
           Viewport_Width  => Viewport_Width,
           Viewport_Height => Viewport_Height);
      --  An expression scales each of its lengths as they come.
      function Part (P : Length_Value) return Float is
        (Float (Html_Root_Font_Size_Px (P, Scale, Viewport_Width, Viewport_Height)));
   begin
      if Root_Font.Unit = Calc then
         return Clamp_Length
           (Pixel_Type (Adi.CSS_Calc.Evaluate (Root_Font, Part'Access)));
      end if;
      --  Resolved against the default size, which carries no content
      --  scale, so em, rem and % take it here along with px and dip.
      if Root_Font.Unit not in Vw | Vh | Vmin | Vmax | Pix then
         return Clamp_Length (Base * Clamp_Length (Pixel_Type'Max (0.01, Scale)));
      end if;

      return Base;
   end Html_Root_Font_Size_Px;

   function Html_Length_To_Px
     (L               : Length_Value;
      Scale           : Pixel_Type;
      Container_Size  : Pixel_Type := 0.0;
      Font_Size       : Pixel_Type := Default_Root_Font_Size_Px;
      Root_Font_Size  : Pixel_Type := Default_Root_Font_Size_Px;
      Viewport_Width  : Pixel_Type := 0.0;
      Viewport_Height : Pixel_Type := 0.0) return Pixel_Type
   is
      --  An expression scales each of its lengths as they come.
      function Part (P : Length_Value) return Float is
        (Float (Html_Length_To_Px
                  (P, Scale, Container_Size, Font_Size, Root_Font_Size,
                   Viewport_Width, Viewport_Height)));
   begin
      if L.Unit = Calc then
         return Clamp_Length (Pixel_Type (Adi.CSS_Calc.Evaluate (L, Part'Access)));
      elsif L.Unit in Px | Dip | Pix and then L.Amount = 0.0 then
         --  What the positive scales below leave of a zero, its sign kept.
         return Pixel_Type (L.Amount);
      end if;

      declare
         Base : constant Pixel_Type :=
           Length_To_Px
             (L,
              Container_Size  => Container_Size,
              Font_Size       => Font_Size,
              Root_Font_Size  => Root_Font_Size,
              Viewport_Width  => Viewport_Width,
              Viewport_Height => Viewport_Height);
      begin
         if L.Unit in Px | Dip then
            return Clamp_Length (Base * Clamp_Length (Pixel_Type'Max (0.01, Scale)));
         end if;
         return Base;
      end;
   end Html_Length_To_Px;

   --  Resolve a style's font-size to device pixels, mirroring the global
   --  Font_Length_To_Px: Html_Length_To_Px plus the active text scale. The
   --  render path draws Text_Part items through Font_Length_To_Px (which
   --  applies the text scale), so measurement must apply it too — otherwise
   --  measured word advances come out narrower than the drawn glyphs and
   --  words overlap horizontally under an active text scale.
   function Html_Font_Size_To_Px
     (Style           : Resolved_Style;
      Scale           : Pixel_Type;
      Root_Font_Size  : Pixel_Type;
      Viewport_Width  : Pixel_Type;
      Viewport_Height : Pixel_Type) return Pixel_Type
   is
   begin
      return Pixel_Type'Max
        (1.0,
         Html_Length_To_Px
           (Style.Font_Size,
            Scale,
            Container_Size  => Default_Font_Px (Scale),
            Font_Size       => Default_Font_Px (Scale),
            Root_Font_Size  => Root_Font_Size,
            Viewport_Width  => Viewport_Width,
            Viewport_Height => Viewport_Height)
         * Get_Active_Text_Scale);
   end Html_Font_Size_To_Px;

   function Measure_Text
     (Doc   : in out Document_State;
      Style : Resolved_Style;
      S     : String;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type;
      Shaping : Adi.Bidi.Shaping := Adi.Bidi.Shape_Default) return Size_2D
   is
      use type Adi.Bidi.Shaping;
      Started : constant Adi.Clock.Time := Adi.Clock.Now;
      Font_Px : constant Pixel_Type :=
        Html_Font_Size_To_Px
          (Style, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Font_Attrs : constant Adi.Font.Font_Attributes :=
        Adi.Font.Make_Attributes
          (Family     => Style.Font_Family,
           Size       => Float (Font_Px),
           Weight     => Style.Font_Weight,
           Style      => Style.Font_Style,
           Decoration => Style.Text_Decoration);
      Measured : Size_2D;
      Face     : Natural := 0;
      Kept     : Boolean := S'Length <= Max_Kept_Measure_Bytes;
      Hit      : Boolean := False;
      --  The face's place, then the text: of a bounded length.
      Key      : String (1 .. Max_Kept_Measure_Bytes + 1);
   begin
      if Kept then
         if Adi.Font."/=" (Doc.Measure_Fonts, Adi.Font.Environment_Generation) then
            Doc.Measures.Clear;
            Doc.Measure_Face_Count := 0;
            Doc.Last_Measure_Face := 0;
            Doc.Measure_Fonts := Adi.Font.Environment_Generation;
         end if;
         Face := Face_Of (Doc, Font_Attrs, Shaping);
         Kept := Face /= 0;
      end if;
      if Kept then
         Key (1) := Character'Val (Face);
         Key (2 .. S'Length + 1) := S;
         declare
            Found : constant Measure_Maps.Cursor := Doc.Measures.Find (Key (1 .. S'Length + 1));
         begin
            if Measure_Maps.Has_Element (Found) then
               Measured := Measure_Maps.Element (Found);
               Hit := True;
            end if;
         end;
      end if;
      if not Hit then
         Measured :=
           (if Shaping = Adi.Bidi.Shape_Default
            then Adi.Font.Measure_Text (Attrs => Font_Attrs, Content => S)
            else Adi.Font.Measure_Text
                   (Attrs => Font_Attrs, Content => S, RTL => Shaping = Adi.Bidi.Shape_RTL));
         Text_Measures := Text_Measures + 1;
         Text_Time := Text_Time + Since (Started);
         if Kept then
            if Natural (Doc.Measures.Length) >= Max_Kept_Measures then
               Doc.Measures.Clear;
            end if;
            Doc.Measures.Insert (Key (1 .. S'Length + 1), Measured);
         end if;
      end if;

      --  No face opened: text that draws nothing has a height.
      if S'Length > 0 and then Measured.Height <= 0.0 then
         return
           (Width  => Pixel_Type'Max (1.0, Pixel_Type (S'Length) * Font_Px * 0.55),
            Height => Pixel_Type'Max (1.0, Font_Px * 1.2));
      end if;

      return Measured;
   end Measure_Text;

   function Hyphen (Style : Resolved_Style) return String is
      use type Adi.SDL.TTF.TTF_Font_Access;
      Code : constant := 16#2010#;
      --  One no text is drawn in, so that it has no coverage faces to
      --  answer for it.
      Face : constant Adi.SDL.TTF.TTF_Font_Access :=
        Adi.Font.Get_TTF_Font
          (Adi.Font.Make_Attributes
             (Family     => Style.Font_Family,
              Size       => 1.0,
              Weight     => Style.Font_Weight,
              Style      => Style.Font_Style,
              Decoration => Default_Text_Decoration,
              Wrap_Align => Adi.Font.Wrap_Right));
   begin
      return
        (if Face /= null and then Boolean (Adi.SDL.TTF.TTF_FontHasGlyph (Face, Code))
         then Adi.UTF8.Encode (Code) else "-");
   end Hyphen;

   --  The face a style's text is set in, as Adi.Font measured it.
   function Face_Metrics
     (Style           : Resolved_Style;
      Font_Px         : Pixel_Type) return Adi.Font.Font_Metrics is
     (Adi.Font.Metrics
        (Adi.Font.Make_Attributes
           (Family     => Style.Font_Family,
            Size       => Float (Font_Px),
            Weight     => Style.Font_Weight,
            Style      => Style.Font_Style,
            Decoration => Style.Text_Decoration)));

   --  A line's height in Style's face, Face, at Font_Px.
   function Line_Height_In
     (Style : Resolved_Style;
      Face  : Adi.Font.Font_Metrics;
      Font_Px : Pixel_Type;
      Scale : Pixel_Type;
      Root_Font_Size : Pixel_Type;
      Viewport_Width : Pixel_Type;
      Viewport_Height : Pixel_Type) return Pixel_Type
   is
      --  An M's height, or what a face that does not open would give it.
      M_H     : constant Pixel_Type :=
        (if Face.Valid and then Face.M_Height > 0.0 then Pixel_Type (Face.M_Height)
         else Pixel_Type'Max (1.0, Font_Px * 1.2));
      Natural_Line : Pixel_Type := Pixel_Type'Max (1.0, M_H);
   begin
      if Face.Valid then
         Natural_Line := Pixel_Type'Max (Natural_Line, Pixel_Type (Face.Line_Skip));
      end if;

      return
        (case Style.Line_Height.Kind is
            when LH_Normal => Natural_Line,
            when LH_Number =>
              Pixel_Type'Max
                (0.0, Clamp_Length (Clamp_Length (Font_Px)
                                    * Pixel_Type (Clamp_Length (Style.Line_Height.Multiplier)))),
            when LH_Length =>
              Pixel_Type'Max
                (0.0,
                 Html_Length_To_Px
                   (Style.Line_Height.Height,
                    Scale,
                    Container_Size => Font_Px,
                    Font_Size      => Font_Px,
                    Root_Font_Size => Root_Font_Size,
                    Viewport_Width => Viewport_Width,
                    Viewport_Height => Viewport_Height)));
   end Line_Height_In;

   function Measure_Line
     (Style           : Resolved_Style;
      Scale           : Pixel_Type;
      Root_Font_Size  : Pixel_Type;
      Viewport_Width  : Pixel_Type;
      Viewport_Height : Pixel_Type) return Line_Metrics
   is
      Font_Px : constant Pixel_Type :=
        Html_Font_Size_To_Px
          (Style, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Face    : constant Adi.Font.Font_Metrics := Face_Metrics (Style, Font_Px);
      --  No face, or one that says nothing: the shares of a usual one.
      Known   : constant Boolean := Face.Valid and then Face.Ascent > 0.0;
      Ascent  : constant Pixel_Type := (if Known then Pixel_Type (Face.Ascent) else Font_Px * 0.96);
      Descent : constant Pixel_Type :=
        (if Known then Pixel_Type'Max (0.0, Pixel_Type (Face.Descent)) else Font_Px * 0.24);
      Line_H  : constant Pixel_Type :=
        Line_Height_In
          (Style, Face, Font_Px, Scale, Root_Font_Size, Viewport_Width, Viewport_Height);
      Above   : constant Pixel_Type :=
        Ascent + Pixel_Type'Floor ((Line_H - Ascent - Descent) / 2.0);
   begin
      return (Ascent  => Ascent,
              Descent => Descent,
              Above   => Above,
              Below   => Line_H - Above,
              others  => <>);
   end Measure_Line;

   function Line_Key_Of (S : Resolved_Style) return Line_Key is
     ((S.Font_Family, S.Font_Size, S.Font_Weight, S.Font_Style, S.Text_Decoration,
       S.Line_Height));

end Adi.Widget.Html_View.Metrics;
