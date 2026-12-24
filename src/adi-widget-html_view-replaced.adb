--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.UTF8;
with Adi.Widget.Html_View.Images;       use Adi.Widget.Html_View.Images;
with Adi.Widget.Html_View.Layout_Boxes; use Adi.Widget.Html_View.Layout_Boxes;
with Adi.Widget.Html_View.Metrics;      use Adi.Widget.Html_View.Metrics;
with Adi.Widget.Html_View.Layout_Items; use Adi.Widget.Html_View.Layout_Items;
with Adi.Widget.Html_View.Lines;
with Adi.Widget.Html_View.Markup;       use Adi.Widget.Html_View.Markup;
with Adi.Widget.Html_View.SVG;
with Adi.Widget.Html_View.Work;

package body Adi.Widget.Html_View.Replaced is

   --  The image inline svg Node, styled Style, is drawn as, its lengths
   --  of the layout's in CSS px.
   function Inline_SVG_Of
     (C     : Layout_Context;
      Node  : Positive;
      Style : Resolved_Style) return Adi.Image.Image_Handle
   with No_Inline;

   --  An img's width and height attributes as a ratio, both lengths
   --  above zero; else 0.
   function Attribute_Ratio (C : Layout_Context; Node_Index : Positive) return Pixel_Type
   with No_Inline;

   function Attribute_Ratio (C : Layout_Context; Node_Index : Positive) return Pixel_Type is
      W : constant Opt_Size.Optional :=
        Dimension_Attribute
          (To_String (C.View.all.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Width_Attr),
           Nonzero => True);
      H : constant Opt_Size.Optional :=
        Dimension_Attribute
          (To_String (C.View.all.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Height_Attr),
           Nonzero => True);
   begin
      if Opt_Size.Is_Set (W) and then Opt_Size.Is_Set (H)
        and then W.Value.Size.Unit = Px and then H.Value.Size.Unit = Px
        and then H.Value.Size.Amount > 0.0
      then
         return Pixel_Type (W.Value.Size.Amount / H.Value.Size.Amount);
      end if;
      return 0.0;
   end Attribute_Ratio;

   --  An outermost svg's natural size, Style its style: its width and
   --  height attributes where they are absolute lengths (a number is px;
   --  em and ex are of its font), and their ratio when both are, else
   --  its viewBox's (SVG 2 8.2, CSS Images 3 4.1).
   function SVG_Natural
     (C : Layout_Context; Node_Index : Positive; Style : Resolved_Style) return Natural_Size
   with No_Inline;

   function Inline_SVG_Of
     (C     : Layout_Context;
      Node  : Positive;
      Style : Resolved_Style) return Adi.Image.Image_Handle
   is
      Self   : Html_View renames C.View.all;
      One_Px : constant Pixel_Type :=
        Pixel_Type'Max (0.01, Html_Length_To_Px (Px (1.0), Self.Content_Scale));
   begin
      return Adi.Widget.Html_View.SVG.Inline_SVG_Image
        (Self, Node, Style,
         (Font_Px      => Float (Layout_Boxes.Local_Font_Size_Px (C, Style) / One_Px),
          Root_Font_Px => Float (C.Root_Font_Px / One_Px),
          View_W       => Float (C.Content.Width / One_Px),
          View_H       => Float (C.Content.Height / One_Px)));
   end Inline_SVG_Of;

   function SVG_Natural
     (C : Layout_Context; Node_Index : Positive; Style : Resolved_Style) return Natural_Size
   is
      Self  : Html_View renames C.View.all;
      --  The start tag's attributes, on the secondary stack.
      Raw   : String renames To_String (Self.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Raw_Attrs);
      Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);

      --  A number, optionally signed, with a fraction and an exponent,
      --  from I on; I moves past it. False where there is none. Read
      --  digit by digit, so a long one costs no stack.
      function Number (S : String; I : in out Positive; V : out Float) return Boolean is
         First    : constant Positive := I;
         Negative : Boolean := False;
         Seen     : Boolean := False;
         Mant     : Long_Float := 0.0;
         Exp      : Integer := 0;
         Exp_Part : Integer := 0;
         Exp_Neg  : Boolean := False;

         procedure Digit (D : Character; Fraction : Boolean) is
         begin
            Seen := True;
            if Mant < 1.0E30 then
               Mant := Mant * 10.0 + Long_Float (Character'Pos (D) - Character'Pos ('0'));
               if Fraction then
                  Exp := Exp - 1;
               end if;
            elsif not Fraction then
               Exp := Integer'Min (Exp + 1, 1_000);
            end if;
         end Digit;
      begin
         V := 0.0;
         if I <= S'Last and then S (I) in '+' | '-' then
            Negative := S (I) = '-';
            I := I + 1;
         end if;
         while I <= S'Last and then S (I) in '0' .. '9' loop
            Digit (S (I), Fraction => False);
            I := I + 1;
         end loop;
         if I <= S'Last and then S (I) = '.' then
            I := I + 1;
            while I <= S'Last and then S (I) in '0' .. '9' loop
               Digit (S (I), Fraction => True);
               I := I + 1;
            end loop;
         end if;
         if not Seen then
            I := First;
            return False;
         end if;
         if I < S'Last and then S (I) in 'e' | 'E'
           and then (S (I + 1) in '0' .. '9'
                     or else (I + 1 < S'Last and then S (I + 1) in '+' | '-'
                              and then S (I + 2) in '0' .. '9'))
         then
            I := I + 1;
            if S (I) in '+' | '-' then
               Exp_Neg := S (I) = '-';
               I := I + 1;
            end if;
            while I <= S'Last and then S (I) in '0' .. '9' loop
               Exp_Part := Integer'Min (Exp_Part * 10 + Character'Pos (S (I)) - Character'Pos ('0'), 1_000);
               I := I + 1;
            end loop;
         end if;
         Exp := Exp + (if Exp_Neg then -Exp_Part else Exp_Part);
         if Mant = 0.0 then
            V := 0.0;
         elsif Exp > 30 then
            V := Float'Last;
         elsif Exp < -60 then
            V := 0.0;
         else
            V := Float (Long_Float'Min (Long_Float (Float'Last), Mant * 10.0 ** Exp));
         end if;
         if Negative then
            V := -V;
         end if;
         return True;
      end Number;

      --  A length attribute, an absolute length above zero, in device
      --  px; 0 for any other (a percentage among them).
      function Absolute (Name : String) return Pixel_Type is
         Found : Boolean;
         V     : constant String := Trimmed (Find_Attribute (Raw, Name, Found));
         I     : Positive := V'First;
         N     : Float;
      begin
         if not Found or else V'Length = 0 or else not Number (V, I, N)
           or else N <= 0.0 or else N >= 1.0E6
         then
            return 0.0;
         end if;
         declare
            Unit : constant String := (if I > V'Last then "" else Lower (V (I .. V'Last)));
            Font : constant Pixel_Type :=
              (if Unit in "em" | "ex" then Local_Font_Size_Px (C, Style) else 0.0);
            Px_N : constant Pixel_Type := Pixel_Type (N) * Scale;
         begin
            return
              (if Unit in "" | "px" then Px_N
               elsif Unit = "em" then Pixel_Type (N) * Font
               elsif Unit = "ex" then Pixel_Type (N) * Font / 2.0
               elsif Unit = "in" then Px_N * 96.0
               elsif Unit = "cm" then Px_N * 96.0 / 2.54
               elsif Unit = "mm" then Px_N * 96.0 / 25.4
               elsif Unit = "q" then Px_N * 96.0 / 101.6
               elsif Unit = "pt" then Px_N * 96.0 / 72.0
               elsif Unit = "pc" then Px_N * 16.0
               else 0.0);
         end;
      end Absolute;

      --  The viewBox's ratio, or 0.
      function View_Box_Ratio return Pixel_Type is
         Found : Boolean;
         V     : constant String := Find_Attribute (Raw, "viewBox", Found);
         I     : Positive := V'First;
         Parts : array (1 .. 4) of Float := [others => 0.0];
      begin
         if not Found then
            return 0.0;
         end if;
         for K in Parts'Range loop
            while I <= V'Last and then V (I) in ' ' | ',' | ASCII.HT | ASCII.LF | ASCII.CR loop
               I := I + 1;
            end loop;
            if not Number (V, I, Parts (K)) then
               return 0.0;
            end if;
         end loop;
         if Parts (3) > 0.0 and then Parts (4) > 0.0 and then Parts (3) < 1.0E9
           and then Parts (4) < 1.0E9
         then
            return Pixel_Type (Parts (3) / Parts (4));
         end if;
         return 0.0;
      end View_Box_Ratio;

      W : constant Pixel_Type := Absolute ("width");
      H : constant Pixel_Type := Absolute ("height");
      R : constant Pixel_Type := View_Box_Ratio;
   begin
      return (W     => W,
              H     => H,
              Ratio => (if W > 0.0 and then H > 0.0 then W / H else R));
   end SVG_Natural;

   --  A fallback box's style: on a line a non-replaced inline element,
   --  so its sizes do not apply, laid out as an inline-block; any other
   --  box keeps its sizes and clips its content when it has one.
   procedure Fallback_Style (Style : in out Resolved_Style; Inline : Boolean; Box : in out Replaced_Box)
   with No_Inline;

   procedure Fallback_Style (Style : in out Resolved_Style; Inline : Boolean; Box : in out Replaced_Box) is
   begin
      if Inline then
         Style.Display := Inline_Block;
         Style.Width := (Kind => Auto);
         Style.Height := (Kind => Auto);
      else
         if Is_Block_Level (Style) then
            Style.Display := Block;
         elsif Is_Atomic_Display (Style) then
            Style.Display := Inline_Block;
         end if;
      end if;
      --  Its content is clipped to its content box, as browsers' sheets
      --  have it (overflow: clip; overflow-clip-margin: content-box).
      Box.Clip := True;
   end Fallback_Style;

   procedure Classify
     (C          : in out Layout_Context;
      Node_Index : Positive;
      Style      : in out Resolved_Style;
      Inline     : Boolean;
      Box        : out Replaced_Box)
   is
      Self : Html_View renames C.View.all;
      Tag  : constant String :=
        To_String (Self.Doc.Nodes.Constant_Reference (Node_Index).Tag_Name);
      Will_Fail : Boolean := False;
   begin
      Box := (others => <>);
      if Tag = "svg" then
         Box.Mode := Picture;
         Box.Img := Inline_SVG_Of (C, Node_Index, Style);
         Box.Nat := SVG_Natural (C, Node_Index, Style);
         return;
      elsif Tag /= "img" then
         return;
      end if;

      declare
         Src_U  : constant Unbounded_String :=
           Self.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Src_Attr;
         Src    : constant String := To_String (Src_U);
         Absent : constant Absent_Maps.Cursor := C.Absent_Images.Find (Src_U);
         Answer : Asset_Result := (State => Failed);
      begin
         --  Asked once a layout for a source it has no image for, which
         --  answer it gave kept; one naming no source will not come.
         if Absent_Maps.Has_Element (Absent) then
            Answer :=
              (if Absent_Maps.Element (Absent) then (State => Failed) else (State => Pending));
         elsif Src'Length > 0 then
            Answer := Load_Asset (Self, Src);
         end if;
         if Answer.State = Available then
            declare
               Scale : constant Pixel_Type := Pixel_Type'Max (0.01, Self.Content_Scale);
               W, H  : Pixel_Type;
            begin
               Box.Img := Answer.Image;
               Adi.Image.Get_Size (Box.Img, W, H);
               Box.Mode := Picture;
               Box.Nat := (W     => W * Scale,
                           H     => H * Scale,
                           Ratio => (if W > 0.0 and then H > 0.0 then W / H else 0.0));
            end;
            return;
         end if;
         --  A measurement holds while the answer it was made under does
         --  (Keep_Trials).
         if Src'Length > 0 then
            C.Absent_Images.Include (Src_U, Answer.State = Failed);
            Note_Unloaded (C, Src_U, Failed => Answer.State = Failed);
         end if;
         Will_Fail := Answer.State = Failed;
      end;

      --  No image: what HTML 15.4.1 renders, as Chromium does. Its width
      --  and height attributes, both lengths, give it their ratio until
      --  it has an image (HTML 15.4.4, aspect-ratio: auto w / h).
      Box.Nat.Ratio := Attribute_Ratio (C, Node_Index);
      declare
         Quirky   : constant Boolean := Self.Doc.Mode = Quirks;
         Has_Text : constant Boolean :=
           Length (Self.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Alt_Attr) > 0;
         --  It will not come: it names no source, or the asset
         --  callback said so.
         Failed   : constant Boolean := Will_Fail;
      begin
         --  Quirks mode makes a size on one side the other's.
         if Quirky then
            if Style.Width.Kind = Fixed and then Style.Height.Kind /= Fixed then
               Style.Height := Style.Width;
            elsif Style.Height.Kind = Fixed and then Style.Width.Kind /= Fixed then
               Style.Width := Style.Height;
            end if;
         end if;

         --  Its size known, it is the box its image will fill: empty
         --  until the image comes, as Chromium leaves one loading. Once
         --  it will not come, it is that box only without alt text or in
         --  quirks mode, its alt text clipped in it (HTML 15.4.1).
         if (Style.Width.Kind = Fixed or else Box.Nat.Ratio > 0.0)
           and then (Style.Height.Kind = Fixed or else Box.Nat.Ratio > 0.0)
           and then (not Failed or else not Has_Text or else Quirky)
         then
            if Failed and then Has_Text then
               Box.Mode := Fallback;
               Box.Content := Alt_Text;
               Box.Clip := True;
               Box.Sized_Alt := True;
               if Inline then
                  Style.Display := Inline_Block;
               end if;
            else
               Box.Mode := Picture;
            end if;
            return;
         end if;

         --  Without a size it represents its alt text, or nothing (HTML
         --  15.4.1).
         Box.Mode := Fallback;
         Box.Content := (if Has_Text then Alt_Text else No_Content);
         Fallback_Style (Style, Inline, Box);
      end;
   end Classify;

   function Alt_Text_Of (C : Layout_Context; Node_Index : Positive) return String is
      Alt  : constant Unbounded_String :=
        C.View.all.Doc.Nodes.Constant_Reference (Node_Index).Attrs.Alt_Attr;
      Last : Natural := Natural'Min (Length (Alt), Max_Alt_Text_Bytes);
   begin
      while Last > 0 and then Last < Length (Alt)
        and then UTF8.Is_Continuation (Element (Alt, Last + 1))
      loop
         Last := Last - 1;
      end loop;
      return Slice (Alt, 1, Last);
   end Alt_Text_Of;

   procedure Fallback_Widths
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Content      : Fallback_Content;
      Style        : Resolved_Style;
      Insets_W     : Pixel_Type;
      Of_W         : Pixel_Type;
      Min_W, Max_W : out Pixel_Type)
   is
      None : constant Pixel_Type := Pixel_Type'Last;
      Decl : constant Pixel_Type := Box_Px (C, Style.Width, Of_W, Style, Insets_W);
      Text_Min, Text_Max : Pixel_Type := 0.0;
   begin
      if Decl /= None then
         Min_W := Decl;
         Max_W := Decl;
         return;
      end if;
      if Content = Alt_Text then
         declare
            Alt : constant String := Alt_Text_Of (C, Node_Index);
         begin
            Add_Work (C, 1 + Alt'Length / Work.Text_Bytes_Per_Unit);
            Lines.Text_Widths (C, Alt, Style, Text_Min, Text_Max);
         end;
      end if;
      declare
         Lo : constant Pixel_Type := Box_Px (C, Style.Min_Width, Of_W, Style, Insets_W);
         Hi : constant Pixel_Type := Box_Px (C, Style.Max_Width, Of_W, Style, Insets_W);
      begin
         Max_W := Pixel_Type'Min (Text_Max + Insets_W, Hi);
         Min_W := Pixel_Type'Min (Text_Min + Insets_W, Hi);
         if Lo /= None then
            Max_W := Pixel_Type'Max (Max_W, Lo);
            Min_W := Pixel_Type'Max (Min_W, Lo);
         end if;
         Max_W := Pixel_Type'Max (Max_W, Insets_W);
         Min_W := Pixel_Type'Max (Min_W, Insets_W);
      end;
   end Fallback_Widths;

   function Classified_Style
     (C            : in out Layout_Context;
      Node_Index   : Positive;
      Parent_Style : Resolved_Style;
      Box          : out Replaced_Box) return Resolved_Style
   is
   begin
      return S : Resolved_Style := Element_Style (C, Node_Index, Parent_Style) do
         Box := (others => <>);
         if S.Display not in Display_None | Display_Contents then
            Classify (C, Node_Index, S, Inline => False, Box => Box);
         end if;
      end return;
   end Classified_Style;

end Adi.Widget.Html_View.Replaced;
