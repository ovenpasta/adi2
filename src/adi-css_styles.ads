--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Adi.Core;
with Adi.Image;
private with Ada.Unchecked_Conversion;
private with Adi.Value_Arenas;

package Adi.CSS_Styles is

   --  The body holds the gradient and text stores.
   pragma Elaborate_Body;

   generic
      type Value_Type is private;
      Default : Value_Type;
   package Optional_Values is
      type State_Kind is (Undefined, None, Set);

      type Optional (State : State_Kind := Undefined) is record
         case State is
            when Undefined | None => null;
            when Set => Value : Value_Type;
         end case;
      end record;

      function Unset return Optional is ((State => Undefined));
      function Cleared return Optional is ((State => None));
      function Val (V : Value_Type) return Optional is ((State => Set, Value => V));

      function Merge (Base, Override : Optional) return Optional is
         (if Override.State = Undefined then Base else Override);

      function Resolve (O : Optional) return Value_Type is
         (case O.State is
            when Undefined | None => Default,
            when Set => O.Value);

      function Is_Set (O : Optional) return Boolean is (O.State = Set);
      function Is_None (O : Optional) return Boolean is (O.State = None);
      --  Named at all, as against never mentioned.
      function Is_Specified (O : Optional) return Boolean is
        (O.State /= Undefined);
      function Get_Default return Value_Type is (Default);
   end Optional_Values;

   -------------------------------------------------
   -- Text a style value names
   -------------------------------------------------

   --  An asset path, a marker string or a font-family list, interned
   --  in the body. See docs/css_styling.md.
   Max_CSS_Text_Length : constant := 4096;

   --  Equal ids are equal texts within one store; ids from two stores
   --  (a document's and the application's) are compared by value
   --  (Text_Of).
   type CSS_Text_Id is new Natural;

   --  The empty string, and the answer for text past the limit.
   No_CSS_Text : constant CSS_Text_Id := 0;

   --  Text past Max_CSS_Text_Length answers No_CSS_Text and reports
   --  through Adi.Log.
   function Intern_Text (Text : String) return CSS_Text_Id;

   function Text_Of (Id : CSS_Text_Id) return String;

   --  Distinct strings the store holds, and the storage elements they
   --  occupy: the characters, the spans, and the index from a string
   --  back to its id. The store never releases, so both rise with the
   --  vocabulary an application names and never fall.
   function Interned_Texts return Natural;
   function Interned_Text_Bytes return Natural;

   -------------------------------------------------
   -- Units
   -------------------------------------------------

   --  Pix is an Adi extension: one renderer pixel, outside the DIP and UI
   --  scales and the px -> dip mapping. A font size in pix still takes
   --  the accessibility text scale.
   --  Vw, Vh, Vmin and Vmax are percentages of the viewport's width,
   --  height, smaller and larger side (CSS Values 4 6.1.2).
   --  Calc is a calc(), min(), max() or clamp() expression: Amount names
   --  it in Adi.CSS_Calc's table, and only Adi.CSS_Calc reads it.
   type CSS_Unit is (Px, Dip, Em, Root_Em, Pct, Vw, Vh, Vmin, Vmax, Pix, Calc);

   type Length_Value is record
      Amount : Float := 0.0;
      Unit   : CSS_Unit := Px;
   end record;

   function Px (V : Float) return Length_Value is ((Amount => V, Unit => Px));
   function Px (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Px));
   function Pix (V : Float) return Length_Value is ((Amount => V, Unit => Pix));
   function Pix (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Pix));
   function Dip (V : Float) return Length_Value is ((Amount => V, Unit => Dip));
   function Dip (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Dip));
   function Em (V : Float) return Length_Value is ((Amount => V, Unit => Em));
   function Em (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Em));
   function Root_Em (V : Float) return Length_Value is ((Amount => V, Unit => Root_Em));
   function Root_Em (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Root_Em));
   function Pct (V : Float) return Length_Value is ((Amount => V, Unit => Pct));
   function Pct (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Pct));
   function Vw (V : Float) return Length_Value is ((Amount => V, Unit => Vw));
   function Vw (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Vw));
   function Vh (V : Float) return Length_Value is ((Amount => V, Unit => Vh));
   function Vh (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Vh));
   function Vmin (V : Float) return Length_Value is ((Amount => V, Unit => Vmin));
   function Vmin (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Vmin));
   function Vmax (V : Float) return Length_Value is ((Amount => V, Unit => Vmax));
   function Vmax (V : Integer) return Length_Value is ((Amount => Float (V), Unit => Vmax));

   Zero_Length : constant Length_Value := (Amount => 0.0, Unit => Px);

   -------------------------------------------------
   -- Colors
   -------------------------------------------------

   type Named_Color is (
      Black,
      White,
      Red,
      Green,
      Blue,
      Yellow,
      Orange,
      Purple,
      Gray,
      Light_Gray,
      Dark_Gray,
      Silver,
      Maroon,
      Fuchsia,
      Lime,
      Olive,
      Navy,
      Teal,
      Aqua,
      Alice_Blue,
      Antique_White,
      Aqua_Marine,
      Azure,
      Beige,
      Bisque,
      Blanched_Almond,
      Blue_Violet,
      Brown,
      Burly_Wood,
      Cadet_Blue,
      Chartreuse,
      Chocolate,
      Coral,
      Cornflower_Blue,
      Corn_Silk,
      Crimson,
      Cyan,
      Dark_Blue,
      Dark_Cyan,
      Dark_Goldenrod,
      Dark_Green,
      Dark_Khaki,
      Dark_Magenta,
      Dark_Olive_Green,
      Dark_Orange,
      Dark_Orchid,
      Dark_Red,
      Dark_Salmon,
      Dark_Sea_Green,
      Dark_Slate_Blue,
      Dark_Slate_Gray,
      Dark_Slate_Grey,
      Dark_Turquoise,
      Dark_Violet,
      Deep_Pink,
      Deep_Sky_Blue,
      Dim_Gray,
      Dim_Grey,
      Dodger_Blue,
      Fire_Brick,
      Floral_White,
      Forest_Green,
      Gainsboro,
      Ghost_White,
      Gold,
      Goldenrod,
      Green_Yellow,
      Honey_Dew,
      Hot_Pink,
      Indian_Red,
      Indigo,
      Ivory,
      Khaki,
      Lavender,
      Lavender_Blush,
      Lawn_Green,
      Lemon_Chiffon,
      Light_Blue,
      Light_Coral,
      Light_Cyan,
      Light_Goldenrod_Yellow,
      Light_Green,
      Light_Pink,
      Light_Salmon,
      Light_Sea_Green,
      Light_Sky_Blue,
      Light_Slate_Gray,
      Light_Slate_Grey,
      Light_Steel_Blue,
      Light_Yellow,
      Lime_Green,
      Linen,
      Magenta,
      Medium_Aqua_Marine,
      Medium_Blue,
      Medium_Orchid,
      Medium_Purple,
      Medium_Sea_Green,
      Medium_Slate_Blue,
      Medium_Spring_Green,
      Medium_Turquoise,
      Medium_Violet_Red,
      Midnight_Blue,
      Mint_Cream,
      Misty_Rose,
      Moccasin,
      Navajo_White,
      Old_Lace,
      Olive_Drab,
      Orange_Red,
      Orchid,
      Pale_Goldenrod,
      Pale_Green,
      Pale_Turquoise,
      Pale_Violet_Red,
      Papaya_Whip,
      Peach_Puff,
      Peru,
      Pink,
      Plum,
      Powder_Blue,
      Rosy_Brown,
      Royal_Blue,
      Saddle_Brown,
      Salmon,
      Sandy_Brown,
      Sea_Green,
      Sea_Shell,
      Sienna,
      Sky_Blue,
      Slate_Blue,
      Slate_Gray,
      Slate_Grey,
      Snow,
      Spring_Green,
      Steel_Blue,
      Tan,
      Thistle,
      Tomato,
      Turquoise,
      Violet,
      Wheat,
      White_Smoke,
      Yellow_Green,
      Rebecca_Purple,
      Transparent,
      Inherit,
      Current_Color
   );

   type Color_Kind is (Named, RGB, RGBA);

   type Color_Value (Kind : Color_Kind := Named) is record
      case Kind is
         when Named => Name : Named_Color := Black;
         when RGB   => R, G, B : Natural := 0;
         when RGBA  => RA, GA, BA : Natural := 0; Alpha : Float := 1.0;
      end case;
   end record;

   function C (Name : Named_Color) return Color_Value is
      ((Kind => Named, Name => Name));
   function RGB (R, G, B : Natural) return Color_Value is
      ((Kind => RGB, R => R, G => G, B => B));
   function RGBA (R, G, B : Natural; A : Float) return Color_Value is
      ((Kind => RGBA, RA => R, GA => G, BA => B, Alpha => A));

   Default_Color      : constant Color_Value := C (Inherit);
   Default_Background : constant Color_Value := C (Transparent);
   Default_Border_Color : constant Color_Value := C (Current_Color);

   -------------------------------------------------
   -- Linear Gradient
   -------------------------------------------------

   Max_Gradient_Stops : constant := 16;

   type Gradient_Stop is record
      Color    : Color_Value := C (Black);
      Position : Float       := 0.0;  -- 0.0–1.0; only valid when Has_Pos = True
      Has_Pos  : Boolean     := False;
   end record;

   type Gradient_Stop_Array is array (1 .. Max_Gradient_Stops) of Gradient_Stop;

   type Linear_Gradient_Value is record
      Angle      : Float := 180.0;  -- CSS degrees: 0=to top, 90=to right, 180=to bottom
      Stop_Count : Natural range 0 .. Max_Gradient_Stops := 0;
      Stops      : Gradient_Stop_Array;
   end record;

   --  A gradient the gradient store holds, or none. A handle names an
   --  entry of one store, the application's or one document's (released
   --  with it): equal handles are equal gradients, and handles from two
   --  stores are compared by value (Gradient_Of).
   --  Declared in a package of its own so that its full view is complete
   --  before Background_Image_Value uses it.
   package Gradient_Handles is
      type Gradient_Id is private;
      No_Gradient : constant Gradient_Id;
   private
      type Gradient_Id is new Natural;
      No_Gradient : constant Gradient_Id := 0;
   end Gradient_Handles;

   subtype Gradient_Id is Gradient_Handles.Gradient_Id;
   No_Gradient : Gradient_Id renames Gradient_Handles.No_Gradient;
   function "=" (L, R : Gradient_Id) return Boolean renames Gradient_Handles."=";

   --  The gradient G names; null for No_Gradient, and for a handle whose
   --  document was released: a gradient background then reads as none.
   --  Valid while the store holding it lives: read it, do not keep it.
   function Gradient_Of (G : Gradient_Id) return access constant Linear_Gradient_Value;

   function Gradient_Stop_At
     (Color : Color_Value; Position : Float) return Gradient_Stop is
       ((Color => Color, Position => Position, Has_Pos => True));

   function Gradient_Stop_Auto (Color : Color_Value) return Gradient_Stop is
      ((Color => Color, Position => 0.0, Has_Pos => False));

   -------------------------------------------------
   -- Background Image
   -------------------------------------------------

   --  A list of background layers, the first on top, as a handle into a
   --  store the body holds, on the terms of Paint_Id.
   type Background_Layers_Id is new Natural;
   No_Background_Layers : constant Background_Layers_Id := 0;

   --  Layered_Images, two images or more, is a document's alone.
   type Background_Image_Kind is
     (No_Image, Picture_Image, Url_Image, Linear_Gradient_Image, Layered_Images);

   type Background_Image_Value (Kind : Background_Image_Kind := No_Image) is record
      case Kind is
         when No_Image => null;
         when Picture_Image =>
            Image : Adi.Image.Image_Handle :=
                      Adi.Image.Null_Image_Handle;
         when Url_Image =>
            URI : CSS_Text_Id := No_CSS_Text;
         when Linear_Gradient_Image =>
            Gradient : Gradient_Id := No_Gradient;
         when Layered_Images =>
            Layers   : Background_Layers_Id := No_Background_Layers;
      end case;
   end record
   --  A pointer's alignment, which the record has had: the size of
   --  every style holding one stays as it was.
   with Alignment => Standard'Address_Size / 8;

   function No_Background_Image return Background_Image_Value is
      ((Kind => No_Image));

   function Background_Image (Img : Adi.Image.Image_Handle) return Background_Image_Value is
      ((Kind => Picture_Image, Image => Img));

   --  An empty path, or one past Max_CSS_Text_Length, answers No_Image.
   function Background_Image_URL (URI : String) return Background_Image_Value;

   --  Limits. Listed in docs/limits.md.

   --  Distinct gradients the gradient store holds, some 500 bytes each
   --  with their index (~8 MB). A new gradient past it reads as none
   --  (No_Image); the first refusal is reported through Adi.Log. A
   --  gradient already held is still found.
   Max_Gradients : constant := 16_384;

   --  A gradient shared by handle with every equal one, or none
   --  (No_Image) when it is new and the store holds Max_Gradients.
   function Linear_Gradient
     (Angle : Float; Stops : Gradient_Stop_Array; Count : Natural)
      return Background_Image_Value;

   --  Distinct gradients the store holds, and the storage its values,
   --  pointers and index hold. A gradient is shared by handle so that
   --  equal values compare equal, so the store holds one entry per
   --  distinct gradient for the life of the process.
   function Interned_Gradients return Natural;
   function Interned_Gradient_Bytes return Natural;

   Default_Background_Image : constant Background_Image_Value := (Kind => No_Image);

   -------------------------------------------------
   -- Border Radius
   -------------------------------------------------

   type Corner is (Top_Left, Top_Right, Bottom_Right, Bottom_Left);
   type Corner_Radii is array (Corner) of Length_Value;
   type Radius_Kind is (Gap_Uniform, Per_Corner);

   type Border_Radius_Value (Kind : Radius_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform    => All_Corners : Length_Value := Zero_Length;
         when Per_Corner => Corners : Corner_Radii := [others => Zero_Length];
      end case;
   end record;

   function Radius (All_L : Length_Value) return Border_Radius_Value is
      ((Kind => Gap_Uniform, All_Corners => All_L));
   function Radius (TL, TR, BR, BL : Length_Value) return Border_Radius_Value is
      ((Kind => Per_Corner, Corners => [TL, TR, BR, BL]));
   function Radius (TL_BR, TR_BL : Length_Value) return Border_Radius_Value is
      ((Kind => Per_Corner, Corners => [TL_BR, TR_BL, TL_BR, TR_BL]));

   Default_Radius : constant Border_Radius_Value := Radius (Zero_Length);

   type Corner_Pixels is record
      Top_Left, Top_Right, Bottom_Right, Bottom_Left : Float;
   end record;

   Zero_Corners : constant Corner_Pixels := (0.0, 0.0, 0.0, 0.0);

   function Get_Border_Radius_Px (R : Border_Radius_Value) return Corner_Pixels;

   -------------------------------------------------
   -- Border Style
   -------------------------------------------------

   type Border_Style_Kind is (
      None_Style, Hidden, Dotted, Dashed, Solid, Double,
      Groove, Ridge, Inset, Outset
   );

   type Edge is (Top, Right, Bottom, Left);
   type Edge_Lengths is array (Edge) of Length_Value;
   type Edge_Colors is array (Edge) of Color_Value;
   type Edge_Styles is array (Edge) of Border_Style_Kind;

   -- Border Width
   type Border_Width_Kind is (Gap_Uniform, Per_Edge);

   type Border_Width_Value (Kind : Border_Width_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform  => All_Edges : Length_Value := Zero_Length;
         when Per_Edge => Edges : Edge_Lengths := [others => Zero_Length];
      end case;
   end record;

   function Border_Width (All_L : Length_Value) return Border_Width_Value is
      ((Kind => Gap_Uniform, All_Edges => All_L));
   function Border_Width (Vertical, Horizontal : Length_Value) return Border_Width_Value is
      ((Kind => Per_Edge, Edges => [Top => Vertical, Bottom => Vertical,
                                    Left => Horizontal, Right => Horizontal]));
   function Border_Width (Top, Right, Bottom, Left : Length_Value) return Border_Width_Value is
      ((Kind => Per_Edge, Edges => [Top, Right, Bottom, Left]));

   --  The <line-width> keywords (CSS Backgrounds 3 4.3). Medium is the
   --  initial border and outline width; an edge whose style is none or
   --  hidden, or an outline whose style is none, computes to 0 whatever
   --  its width (To_Border_Width, Resolve).
   Thin_Width   : constant Length_Value := Px (1);
   Medium_Width : constant Length_Value := Px (3);
   Thick_Width  : constant Length_Value := Px (5);

   --  What an edge of style none computes to.
   Default_Border_Width : constant Border_Width_Value := Border_Width (Zero_Length);

   -- Border Color
   type Border_Color_Kind is (Gap_Uniform, Per_Edge);

   type Border_Color_Value (Kind : Border_Color_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform  => All_Edges : Color_Value := Default_Border_Color;
         when Per_Edge => Edges : Edge_Colors := [others => Default_Border_Color];
      end case;
   end record;

   function Border_Color (All_C : Color_Value) return Border_Color_Value is
      ((Kind => Gap_Uniform, All_Edges => All_C));
   function Border_Color (Top, Right, Bottom, Left : Color_Value) return Border_Color_Value is
      ((Kind => Per_Edge, Edges => [Top, Right, Bottom, Left]));

   Default_Border_Color_Val : constant Border_Color_Value := Border_Color (Default_Border_Color);

   -- Border Style
   type Border_Style_Value_Kind is (Gap_Uniform, Per_Edge);

   type Border_Style_Value (Kind : Border_Style_Value_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform  => All_Edges : Border_Style_Kind := None_Style;
         when Per_Edge => Edges : Edge_Styles := [others => None_Style];
      end case;
   end record;

   function Border_Style (All_S : Border_Style_Kind) return Border_Style_Value is
      ((Kind => Gap_Uniform, All_Edges => All_S));
   function Border_Style (Top, Right, Bottom, Left : Border_Style_Kind) return Border_Style_Value is
      ((Kind => Per_Edge, Edges => [Top, Right, Bottom, Left]));

   Default_Border_Style : constant Border_Style_Value := Border_Style (None_Style);

   -------------------------------------------------
   -- Outline (uniform, not per-edge)
   -------------------------------------------------

   type Outline_Style_Kind is (Outline_None, Outline_Solid, Outline_Dashed, Outline_Dotted);

   --  What an outline of style none computes to; Opt_Outline_Width's
   --  initial value is Medium_Width.
   Default_Outline_Width  : constant Length_Value := Zero_Length;
   Default_Outline_Color  : constant Color_Value := C (Current_Color);
   Default_Outline_Style  : constant Outline_Style_Kind := Outline_None;
   Default_Outline_Offset : constant Length_Value := Zero_Length;

   -------------------------------------------------
   -- CSS_Box (padding/margin)
   -------------------------------------------------

   type CSS_Box_Sides is array (Edge) of Length_Value;
   type CSS_Box_Kind is (Gap_Uniform, Axis, Per_Side);

   type CSS_Box_Value (Kind : CSS_Box_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform  => All_Sides : Length_Value := Zero_Length;
         when Axis     => Vertical, Horizontal : Length_Value := Zero_Length;
         when Per_Side => Sides : CSS_Box_Sides := [others => Zero_Length];
      end case;
   end record;

   function CSS_Box (All_L : Length_Value) return CSS_Box_Value is
      ((Kind => Gap_Uniform, All_Sides => All_L));
   function CSS_Box (Vertical, Horizontal : Length_Value) return CSS_Box_Value is
      ((Kind => Axis, Vertical => Vertical, Horizontal => Horizontal));
   function CSS_Box (Top, Right, Bottom, Left : Length_Value) return CSS_Box_Value is
      ((Kind => Per_Side, Sides => [Top, Right, Bottom, Left]));

   Default_CSS_Box : constant CSS_Box_Value := CSS_Box (Zero_Length);

   -------------------------------------------------
   -- Size (width/height/font-size)
   -------------------------------------------------

   type Size_Kind is (Fixed, Auto, Min_Content, Max_Content, Fit_Content);

   type Size_Value (Kind : Size_Kind := Auto) is record
      case Kind is
         when Fixed => Size : Length_Value := Zero_Length;
         when Auto | Min_Content | Max_Content | Fit_Content => null;
      end case;
   end record;

   function Size (L : Length_Value) return Size_Value is
      ((Kind => Fixed, Size => L));

   Auto_Size    : constant Size_Value := (Kind => Auto);
   Min_Content_Size  : constant Size_Value := (Kind => Min_Content);
   Max_Content_Size  : constant Size_Value := (Kind => Max_Content);
   Fit_Content_Size  : constant Size_Value := (Kind => Fit_Content);

   Default_Size      : constant Size_Value := Auto_Size;
   Default_Font_Size : constant Length_Value := Px (16);

   --  box-sizing (CSS Sizing 3, 3.3): which box width, height and
   --  their limits size, the content box or the border box. Only a
   --  document reads it. A widget's box is its border box, and that is
   --  the default here; a document element's initial value is
   --  Document_Box_Sizing, which Adi.Widget.Html_View gives an element
   --  whose rules name no value. Inherit_Box_Sizing is `inherit`, which
   --  the view resolves to its parent's value; no resolved style of an
   --  element holds it.
   type Box_Sizing_Value is (Content_Box_Sizing, Border_Box_Sizing, Inherit_Box_Sizing);
   Default_Box_Sizing  : constant Box_Sizing_Value := Border_Box_Sizing;
   Document_Box_Sizing : constant Box_Sizing_Value := Content_Box_Sizing;

   -------------------------------------------------
   -- Inset (top/right/bottom/left) — auto = "not set"
   -------------------------------------------------

   type Inset_Kind is (Fixed, Auto);

   type Inset_Value (Kind : Inset_Kind := Auto) is record
      case Kind is
         when Fixed => Length : Length_Value := Zero_Length;
         when Auto  => null;
      end case;
   end record;

   function Inset (L : Length_Value) return Inset_Value is
      ((Kind => Fixed, Length => L));

   Auto_Inset    : constant Inset_Value := (Kind => Auto);
   Default_Inset : constant Inset_Value := Auto_Inset;

   -------------------------------------------------
   -- Margin_Value (auto is only valid for margins)
   -------------------------------------------------

   --  `auto` is valid for margin but not for padding or border widths.  A
   --  separate type prevents an auto from slipping into those properties.
   type Margin_Kind is (Fixed, Auto);

   type Margin_Value (Kind : Margin_Kind := Fixed) is record
      case Kind is
         when Fixed => Length : Length_Value := Zero_Length;
         when Auto  => null;
      end case;
   end record;

   function Margin (L : Length_Value) return Margin_Value is
      ((Kind => Fixed, Length => L));

   Zero_Margin    : constant Margin_Value := (Kind => Fixed, Length => Zero_Length);
   Auto_Margin    : constant Margin_Value := (Kind => Auto);
   Default_Margin : constant Margin_Value := Zero_Margin;

   --  Resolved margin: one concrete value per side.  Auto is preserved so
   --  block layout can distribute leftover space; measurement treats it as 0.
   type Margin_Sides is array (Edge) of Margin_Value;

   Zero_Margin_Sides : constant Margin_Sides := [others => Zero_Margin];

-------------------------------------------------
-- Font Properties
-------------------------------------------------

--  Font family (reference to loaded font resource)
type Font_Handle is new Natural;
Null_Font    : constant Font_Handle := 0;
Default_Font : constant Font_Handle := Null_Font;

--  Font family value for CSS cascade: either a resolved handle or a name
--  string that gets resolved at Resolve() time via Font_Name_Resolver.
type Font_Family_Kind is (By_Handle, By_Name);

type Font_Family_Value (Kind : Font_Family_Kind := By_Handle) is record
   case Kind is
      when By_Handle => Handle : Font_Handle := Default_Font;
      when By_Name   => Name   : CSS_Text_Id := No_CSS_Text;
   end case;
end record;

Default_Font_Family : constant Font_Family_Value :=
  (Kind => By_Handle, Handle => Default_Font);

type Font_Weight_Value is (
   Weight_Thin,       -- 100
   Weight_Extra_Light,-- 200
   Weight_Light,      -- 300
   Weight_Normal,     -- 400
   Weight_Medium,     -- 500
   Weight_Semi_Bold,  -- 600
   Weight_Bold,       -- 700
   Weight_Extra_Bold, -- 800
   Weight_Black,      -- 900
   --  bolder and lighter (CSS Fonts 4 2.2): a step from the inherited
   --  weight, which a computed weight has taken.
   Weight_Bolder,
   Weight_Lighter
);
subtype Absolute_Font_Weight is Font_Weight_Value range Weight_Thin .. Weight_Black;
Default_Font_Weight : constant Absolute_Font_Weight := Weight_Normal;

--  Weight computed against the inherited weight, Parent: bolder and
--  lighter by the table of CSS Fonts 4 2.2, any other as it is.
function Computed_Weight
  (Weight : Font_Weight_Value; Parent : Absolute_Font_Weight) return Absolute_Font_Weight is
  (case Weight is
      when Weight_Bolder =>
        (case Parent is
            when Weight_Thin .. Weight_Light       => Weight_Normal,
            when Weight_Normal .. Weight_Medium    => Weight_Bold,
            when Weight_Semi_Bold .. Weight_Black  => Weight_Black),
      when Weight_Lighter =>
        (case Parent is
            when Weight_Thin .. Weight_Medium      => Weight_Thin,
            when Weight_Semi_Bold .. Weight_Bold   => Weight_Normal,
            when Weight_Extra_Bold .. Weight_Black => Weight_Bold),
      when Absolute_Font_Weight => Weight);

type Font_Style_Value is (Style_Normal, Style_Italic, Style_Oblique);
Default_Font_Style : constant Font_Style_Value := Style_Normal;

--  text-decoration-line. The literals before the last are in the order of
--  the sets they name, underline 1, overline 2, line-through 4.
--  Inherit_Decoration is `inherit`, which a document resolves against the
--  element's parent.
type Text_Decoration_Value is (
   Decoration_None,
   Decoration_Underline,
   Decoration_Overline,
   Decoration_Underline_Overline,
   Decoration_Line_Through,
   Decoration_Underline_Line_Through,
   Decoration_Overline_Line_Through,
   Decoration_All_Lines,
   Inherit_Decoration
);
Default_Text_Decoration : constant Text_Decoration_Value := Decoration_None;

subtype Decoration_Line is Text_Decoration_Value
  with Static_Predicate =>
    Decoration_Line in Decoration_Underline | Decoration_Overline | Decoration_Line_Through;

function Draws (V : Text_Decoration_Value; Line : Decoration_Line) return Boolean is
  (Text_Decoration_Value'Pos (V) / Text_Decoration_Value'Pos (Line) mod 2 = 1);

--  text-decoration-style, and -thickness, whose from-font reads as auto.
type Text_Decoration_Style_Value is
  (Decoration_Solid, Decoration_Double, Decoration_Dotted, Decoration_Dashed,
   Decoration_Wavy, Inherit_Decoration_Style);

type Decoration_Thickness_Kind is (Thickness_Auto, Thickness_Inherit, Thickness_Length);
type Decoration_Thickness_Value (Kind : Decoration_Thickness_Kind := Thickness_Auto) is record
   case Kind is
      when Thickness_Auto | Thickness_Inherit => null;
      when Thickness_Length => Length : Length_Value := Zero_Length;
   end case;
end record;

type List_Style_Type_Kind is (
   List_Style_None,
   List_Style_Disc,
   List_Style_Circle,
   List_Style_Square,
   List_Style_Decimal,
   List_Style_Custom_String
);

type List_Style_Type_Value
  (Kind : List_Style_Type_Kind := List_Style_Disc) is record
   case Kind is
      when List_Style_Custom_String =>
         Marker : CSS_Text_Id := No_CSS_Text;
      when others =>
         null;
   end case;
end record;

--  A marker past Max_CSS_Text_Length reads as the empty one.
function List_String (Text : String) return List_Style_Type_Value;

Default_List_Style_Type : constant List_Style_Type_Value :=
  (Kind => List_Style_Disc);

type List_Style_Image_Kind is (
   List_Image_None,
   List_Image_URL
);

type List_Style_Image_Value
  (Kind : List_Style_Image_Kind := List_Image_None) is record
   case Kind is
      when List_Image_URL =>
         URI : CSS_Text_Id := No_CSS_Text;
      when others =>
         null;
   end case;
end record;

No_List_Image : constant List_Style_Image_Value := (Kind => List_Image_None);

--  An empty path, or one past Max_CSS_Text_Length, answers No_List_Image.
function List_Image (URI : String) return List_Style_Image_Value;

type List_Style_Position_Value is (
   List_Outside,
   List_Inside
);

Default_List_Style_Position : constant List_Style_Position_Value := List_Outside;

type White_Space_Value is (
   WS_Normal,
   WS_Nowrap,
   WS_Pre,
   WS_Pre_Wrap,
   WS_Pre_Line
);
Default_White_Space : constant White_Space_Value := WS_Normal;

--  The inline base direction (CSS Writing Modes 3, `direction`).
type Direction_Value is (Dir_LTR, Dir_RTL);
Default_Direction : constant Direction_Value := Dir_LTR;

--  `unicode-bidi`. The HTML view reorders by all of them (Adi.Bidi.
--  Algorithm). A widget's text is not reordered: there Bidi_Override and
--  Bidi_Isolate_Override shape it in its direction whatever it holds, and
--  the other values read as normal.
type Unicode_Bidi_Value is (
   Bidi_Normal,
   Bidi_Embed,
   Bidi_Isolate,
   Bidi_Override,
   Bidi_Isolate_Override,
   Bidi_Plaintext
);
Default_Unicode_Bidi : constant Unicode_Bidi_Value := Bidi_Normal;

type Text_Overflow_Value is (
   Overflow_Clip,
   Overflow_Ellipsis
);
Default_Text_Overflow : constant Text_Overflow_Value := Overflow_Clip;

type Text_Wrap_Mode_Value is (
   TWM_Wrap,       --  text-wrap-mode: wrap (text wraps at soft wrap opportunities)
   TWM_Nowrap      --  text-wrap-mode: nowrap (text does not wrap)
);
Default_Text_Wrap_Mode : constant Text_Wrap_Mode_Value := TWM_Wrap;

type Line_Height_Kind is (LH_Normal, LH_Number, LH_Length);

type Line_Height_Value (Kind : Line_Height_Kind := LH_Normal) is record
   case Kind is
      when LH_Normal => null;
      when LH_Number => Multiplier : Float := 1.2;
      when LH_Length => Height : Length_Value := Zero_Length;
   end case;
end record;

function Line_Height (Mult : Float) return Line_Height_Value is
   ((Kind => LH_Number, Multiplier => Mult));
function Line_Height (L : Length_Value) return Line_Height_Value is
   ((Kind => LH_Length, Height => L));

Normal_Line_Height  : constant Line_Height_Value := (Kind => LH_Normal);
Default_Line_Height : constant Line_Height_Value := Normal_Line_Height;

   -------------------------------------------------
   -- Text Alignment (text-align)
   -------------------------------------------------

   type Text_Align_Value is (
      Text_Left,
      Text_Right,
      Text_Center,
      Text_Justify,
      Text_Start,
      Text_End
   );

   Default_Text_Align : constant Text_Align_Value := Text_Start;

   -------------------------------------------------
   -- Vertical Alignment (vertical-align for inline)
   -------------------------------------------------

   type Vertical_Align_Value is (
      VA_Baseline,
      VA_Top,
      VA_Middle,
      VA_Bottom,
      VA_Text_Top,
      VA_Text_Bottom,
      --  The baseline lowered or raised as for subscripts and
      --  superscripts. Widgets treat these as baseline.
      VA_Sub,
      VA_Super
   );

   Default_Vertical_Align : constant Vertical_Align_Value := VA_Baseline;

   -------------------------------------------------
   -- Object Fit (object-fit for images/video)
   -------------------------------------------------

   type Object_Fit_Value is (
      Fit_Fill,       --  object-fit: fill (stretch to fill, may distort)
      Fit_Contain,    --  object-fit: contain (scale to fit, preserve aspect)
      Fit_Cover,      --  object-fit: cover (scale to cover, may crop)
      Fit_None,       --  object-fit: none (no resizing)
      Fit_Scale_Down  --  object-fit: scale-down (like none or contain, whichever is smaller)
   );

   Default_Object_Fit : constant Object_Fit_Value := Fit_Fill;

   -------------------------------------------------
   -- Object Position (object-position for images)
   -------------------------------------------------

   type Object_Position_Keyword is (
      Pos_Left, Pos_Center, Pos_Right,
      Pos_Top, Pos_Bottom
   );

   type Object_Position_Kind is (Keyword_Pos, Length_Pos);

   type Object_Position_Value (Kind : Object_Position_Kind := Keyword_Pos) is record
      case Kind is
         when Keyword_Pos =>
            H_Keyword : Object_Position_Keyword := Pos_Center;
            V_Keyword : Object_Position_Keyword := Pos_Center;
         when Length_Pos =>
            X_Offset : Length_Value := Pct (50);
            Y_Offset : Length_Value := Pct (50);
      end case;
   end record;

   function Object_Position (H, V : Object_Position_Keyword) return Object_Position_Value is
      ((Kind => Keyword_Pos, H_Keyword => H, V_Keyword => V));
   function Object_Position (X, Y : Length_Value) return Object_Position_Value is
      ((Kind => Length_Pos, X_Offset => X, Y_Offset => Y));

   Default_Object_Position : constant Object_Position_Value :=
      (Kind => Keyword_Pos, H_Keyword => Pos_Center, V_Keyword => Pos_Center);

   -------------------------------------------------
   -- Opacity
   -------------------------------------------------
   use type Adi.Core.Normalized;
   subtype Opacity_Value is Adi.Core.Normalized;
   Opacity_Opaque : constant Opacity_Value := 1.0;
   Opacity_Transparent : constant Opacity_Value := 0.0;
   Default_Opacity : constant Opacity_Value := Opacity_Opaque;

   -------------------------------------------------
   -- Box Shadow
   -------------------------------------------------

   type Box_Shadow_Value is record
      Offset_X      : Length_Value := Zero_Length;
      Offset_Y      : Length_Value := Zero_Length;
      Blur_Radius   : Length_Value := Zero_Length;
      Spread_Radius : Length_Value := Zero_Length;
      Color         : Color_Value  := RGBA (0, 0, 0, 0.25);
   end record;

   No_Shadow : constant Box_Shadow_Value := (others => <>);
   Default_Box_Shadow : constant Box_Shadow_Value := No_Shadow;

   function Shadow (Offset_X, Offset_Y, Blur, Spread : Length_Value;
                    Color : Color_Value) return Box_Shadow_Value is
      ((Offset_X, Offset_Y, Blur, Spread, Color));

   function Shadow (Blur : Length_Value) return Box_Shadow_Value is
      ((Blur_Radius => Blur, others => <>));

   -------------------------------------------------
   -- Transition
   -------------------------------------------------

   type Easing_Kind is (Linear, Ease_In, Ease_Out, Ease_In_Out);

   type Animatable_Property is (
      Prop_Color,
      Prop_Background_Color,
      Prop_Border_Color,
      Prop_Border_Width,
      Prop_Border_Radius,
      Prop_Padding,
      Prop_Margin,
      Prop_Opacity,
      Prop_Box_Shadow,
      Prop_Font_Size);

   type Property_Set is array (Animatable_Property) of Boolean;

   All_Properties : constant Property_Set := [others => True];
   No_Properties  : constant Property_Set := [others => False];

   function Props (P : Animatable_Property) return Property_Set is
      ([for I in Animatable_Property => I = P]);
   function "+" (L, R : Property_Set) return Property_Set is
      ([for P in Animatable_Property => L (P) or R (P)]);
   function "+" (L : Property_Set; R : Animatable_Property) return Property_Set is
      ([L with delta R => True]);

   type Transition_Spec is record
      Duration   : Float := 0.0;          --  Duration in seconds
      Easing     : Easing_Kind := Linear;
      Properties : Property_Set := All_Properties;
   end record;

   No_Transition : constant Transition_Spec := (0.0, Linear, All_Properties);
   Default_Transition : constant Transition_Spec := No_Transition;

   -------------------------------------------------
   -- Overflow
   -------------------------------------------------

   type Overflow_Value is (
      Overflow_Visible,  --  Content not clipped
      Overflow_Hidden,   --  Content clipped, no scrollbars
      Overflow_Scroll,   --  Always show scrollbars
      Overflow_Auto,     --  Scrollbars when needed
      Overflow_Clip      --  Content clipped, not a scroll container
   );

   Default_Overflow : constant Overflow_Value := Overflow_Visible;

   --  The axis clips what overflows it: every value but visible.
   function Overflow_Clips (V : Overflow_Value) return Boolean is
     (V /= Overflow_Visible);

   --  The box is a scroll container on the axis (CSS Overflow 3, 3.1):
   --  hidden, scroll and auto. Such an axis carries no automatic
   --  content minimum and starts a block formatting context; clip does
   --  neither.
   function Is_Scroll_Container (V : Overflow_Value) return Boolean is
     (V in Overflow_Hidden | Overflow_Scroll | Overflow_Auto);

   --  An axis's computed value beside the other's (CSS Overflow 3,
   --  3.1): when the other is a scroll container, visible computes to
   --  auto and clip to hidden. Resolve applies it, for widgets and a
   --  document's elements alike.
   function Computed_Overflow (Own, Other : Overflow_Value) return Overflow_Value is
     (if not Is_Scroll_Container (Other) then Own
      elsif Own = Overflow_Visible then Overflow_Auto
      elsif Own = Overflow_Clip then Overflow_Hidden
      else Own);

   -------------------------------------------------
   -- Cursor
   -------------------------------------------------

   type Cursor_Value is (
      Cursor_Auto,
      Cursor_Default,
      Cursor_Pointer,
      Cursor_Text,
      Cursor_Move,
      Cursor_Not_Allowed,
      Cursor_Wait,
      Cursor_Crosshair,
      Cursor_Grab,
      Cursor_Grabbing,
      Cursor_Resize_NS,
      Cursor_Resize_EW,
      Cursor_Resize_NESW,
      Cursor_Resize_NWSE
   );

   Default_Cursor : constant Cursor_Value := Cursor_Auto;

   -------------------------------------------------
   -- Visibility
   -------------------------------------------------

   type Visibility_Value is (
      Visibility_Visible,
      Visibility_Hidden,
      Visibility_Collapse
   );

   Default_Visibility : constant Visibility_Value := Visibility_Visible;

   -------------------------------------------------
   -- Float and clear
   -------------------------------------------------

   --  Laid out by the HTML view; a widget stylesheet refuses both, and a
   --  widget given one ignores it.
   type Float_Kind is (Float_None, Float_Left, Float_Right);
   type Clear_Kind is (Clear_None, Clear_Left, Clear_Right, Clear_Both);

   Default_Float : constant Float_Kind := Float_None;
   Default_Clear : constant Clear_Kind := Clear_None;

   -------------------------------------------------
   -- content
   -------------------------------------------------

   --  What a ::before or ::after holds in the HTML view; a widget
   --  stylesheet refuses it. Normal and None make no box; Text is the
   --  strings written, joined and unescaped.
   type Content_Kind is (Content_Normal, Content_None, Content_Text);

   type Content_Value is record
      Kind : Content_Kind := Content_Normal;
      Text : CSS_Text_Id := No_CSS_Text;
   end record;

   Default_Content : constant Content_Value := (others => <>);

   -------------------------------------------------
   -- mask-image, mask-size, mask-position
   -------------------------------------------------

   --  The HTML view paints an element's background through the alpha
   --  of mask-image, as icons are drawn; a widget stylesheet refuses all
   --  three. mask-image is a URL or none; mask-position takes
   --  object-position's values, 0% 0% at first.
   type Mask_Size_Kind is (Mask_Auto, Mask_Contain, Mask_Cover, Mask_Lengths);

   --  Mask_Lengths: Width and Height, either auto when its flag says,
   --  which keeps the image's ratio.
   type Mask_Size_Value is record
      Kind                    : Mask_Size_Kind := Mask_Auto;
      Width, Height           : Length_Value := Zero_Length;
      Auto_Width, Auto_Height : Boolean := True;
   end record;

   Default_Mask_Size     : constant Mask_Size_Value := (others => <>);
   Default_Mask_Position : constant Object_Position_Value :=
     Object_Position (Pct (0.0), Pct (0.0));

   -------------------------------------------------
   -- Background layers (documents)
   -------------------------------------------------

   --  One entry of a list: what the longhand the list is of gives one
   --  layer, the other components at their initial values.
   type Background_Layer is record
      Image              : Background_Image_Value := Default_Background_Image;
      Position           : Object_Position_Value := Default_Mask_Position;
      Size               : Mask_Size_Value := Default_Mask_Size;
      Repeat_X, Repeat_Y : Boolean := True;
      Next               : Background_Layers_Id := No_Background_Layers;
   end record;

   --  The list First starts.
   function Background_Layers (First : Background_Layer) return Background_Layers_Id;
   function Layer_Of (Id : Background_Layers_Id) return Background_Layer
     with Pre => Id /= No_Background_Layers;

   --  background-image, -position, -size and -repeat, each a list.
   type Background_Longhand is (Layer_Image, Layer_Position, Layer_Size, Layer_Repeat);
   type Background_Geometry is
     array (Background_Longhand range Layer_Position .. Layer_Repeat) of Background_Layers_Id;

   --  The lists of the last three as a handle into the layers' store;
   --  No_Background_Geometry when all are initial.
   type Background_Geometry_Id is new Natural;
   No_Background_Geometry : constant Background_Geometry_Id := 0;
   function Geometry_Of (Id : Background_Geometry_Id) return Background_Geometry;

   -------------------------------------------------
   -- SVG painting (SVG 2 §13, CSS Fill and Stroke 3)
   -------------------------------------------------

   --  All eleven inherit. They are parsed and resolved for every sheet;
   --  the HTML view draws them on inline SVG.

   --  <paint> = none | <color> | <url> [none | <color>]? | context-fill
   --  | context-stroke (SVG 2 §13.2). currentColor is a <color>,
   --  C (Current_Color), and stays the keyword: a renderer takes it from
   --  the element's own `color`. A url() holds its reference as written;
   --  the renderer resolves it, and takes the fallback when it names no
   --  paint server.
   type Paint_Kind is
     (Paint_None, Paint_Color, Paint_URL,
      Paint_Context_Fill, Paint_Context_Stroke);

   --  What follows a url(): nothing (no paint where the reference is
   --  invalid, SVG 2 §13.2), `none`, or a color.
   type Paint_Fallback is (No_Fallback, Fallback_None, Fallback_Color);

   type Paint_Value (Kind : Paint_Kind := Paint_None) is record
      case Kind is
         when Paint_Color =>
            Color : Color_Value := C (Black);
         when Paint_URL =>
            Reference      : CSS_Text_Id    := No_CSS_Text;
            Fallback       : Paint_Fallback := No_Fallback;
            --  Read where Fallback is Fallback_Color, black otherwise.
            Fallback_Color : Color_Value    := C (Black);
         when Paint_None | Paint_Context_Fill | Paint_Context_Stroke =>
            null;
      end case;
   end record;

   --  A paint as a handle into a store the body holds, one entry per
   --  distinct paint, so a style carries four bytes. A handle names an
   --  entry of one store, the application's or one document's (released
   --  with it): equal handles are equal paints, and handles from two
   --  stores are compared by value (Paint_Of). The four constants are
   --  entries the application's store starts with. Past Max_Paints
   --  entries a new paint is refused.
   type Paint_Id is new Natural;

   No_Paint             : constant Paint_Id := 0;
   Black_Paint          : constant Paint_Id := 1;
   Context_Fill_Paint   : constant Paint_Id := 2;
   Context_Stroke_Paint : constant Paint_Id := 3;

   --  Limits. Listed in docs/limits.md.

   --  Paints the store holds, the four it starts with among them: 1 MB
   --  of values, some 4 MB with the vector's spare capacity and the
   --  index. A new paint past it answers No_Paint and
   --  reports through Adi.Log; a paint already held is still found.
   Max_Paints : constant := 32_768;

   function Intern_Paint (V : Paint_Value) return Paint_Id;
   function Paint_Of (Id : Paint_Id) return Paint_Value;

   function Paint (Color : Color_Value) return Paint_Id is
     (Intern_Paint ((Kind => Paint_Color, Color => Color)));

   --  url(Reference) with its fallback; Color is read only where
   --  Fallback is Fallback_Color.
   function Paint_URL
     (Reference : String;
      Fallback  : Paint_Fallback := No_Fallback;
      Color     : Color_Value    := C (Black)) return Paint_Id
   with Pre => Reference'Length <= Max_CSS_Text_Length;

   --  The paint drawn for a computed one. context-fill and
   --  context-stroke compute to themselves and inherit as keywords; they
   --  are used as the context element's paint, and with no context
   --  element as none (SVG 2 §13.2). Nothing supplies a context element
   --  yet (markers, `use`), so both are used as No_Paint.
   function Used_Paint (Id : Paint_Id) return Paint_Id is
     (if Id in Context_Fill_Paint | Context_Stroke_Paint then No_Paint
      else Id);

   function Interned_Paints return Natural;
   function Interned_Paint_Bytes return Natural;

   --  stroke-dasharray: none, or a list of lengths (SVG 2 §13.5.6), as
   --  a handle into a store of lists the body holds, on the terms of
   --  Paint_Id (compared across stores by Dash_Count and Dash_At); past
   --  Max_Dash_Arrays lists a new one is refused. A
   --  unitless number is a length in px, one user unit. The
   --  list stays as written: an odd count is repeated, and an all-zero
   --  list read as none, by whoever draws it.
   type Dash_Array_Id is new Natural;

   No_Dashes : constant Dash_Array_Id := 0;

   type Dash_Lengths is array (Positive range <>) of Length_Value;

   --  Limits. Listed in docs/limits.md.

   --  Lengths one stroke-dasharray holds. Adi.CSS_Parser drops a longer
   --  declaration and reports it, and tools/css_to_ada.py refuses it.
   Max_Dash_Array_Length : constant := 64;

   --  Lists the store holds: at most 4 MB of lengths before the
   --  vector's spare capacity, and their spans and index. A new list past it answers No_Dashes and reports through
   --  Adi.Log; a list already held is still found.
   Max_Dash_Arrays : constant := 8_192;

   --  An empty list is No_Dashes.
   function Dashes (Lengths : Dash_Lengths) return Dash_Array_Id
   with Pre => Lengths'Length <= Max_Dash_Array_Length;

   function Dash_Count (Id : Dash_Array_Id) return Natural;
   function Dash_At (Id : Dash_Array_Id; I : Positive) return Length_Value
   with Pre => I <= Dash_Count (Id);

   --  Lists held, and the storage their containers hold: the capacity of
   --  the length and span vectors, and the index's buckets, nodes and id
   --  vectors. Allocator headers are not in it.
   function Interned_Dash_Arrays return Natural;
   function Interned_Dash_Array_Bytes return Natural;

   type Fill_Rule_Value is (Fill_Nonzero, Fill_Evenodd);
   type Stroke_Linecap_Value is (Cap_Butt, Cap_Round, Cap_Square);
   type Stroke_Linejoin_Value is (Join_Miter, Join_Round, Join_Bevel);

   --  CSS Fill and Stroke 3 §4.2.5: a value below one is invalid.
   type Miter_Limit_Value is new Float range 1.0 .. Float'Last;

   Default_Fill              : constant Paint_Id := Black_Paint;
   Default_Stroke            : constant Paint_Id := No_Paint;
   Default_Stroke_Width      : constant Length_Value := Px (1);
   Default_Paint_Opacity     : constant Opacity_Value := Opacity_Opaque;
   Default_Fill_Rule         : constant Fill_Rule_Value := Fill_Nonzero;
   Default_Stroke_Linecap    : constant Stroke_Linecap_Value := Cap_Butt;
   Default_Stroke_Linejoin   : constant Stroke_Linejoin_Value := Join_Miter;
   Default_Stroke_Dasharray  : constant Dash_Array_Id := No_Dashes;
   Default_Stroke_Dashoffset : constant Length_Value := Zero_Length;
   Default_Stroke_Miterlimit : constant Miter_Limit_Value := 4.0;

   --  border-collapse (CSS 2.1 17.6): a table's cells' borders kept
   --  apart, or merged into one per edge.
   type Border_Collapse_Value is (Separate_Borders, Collapse_Borders);
   Default_Border_Collapse : constant Border_Collapse_Value := Separate_Borders;

   --  caption-side (CSS 2.1 17.4.1): a caption above its table's box, or
   --  below it.
   type Caption_Side_Value is (Caption_Top, Caption_Bottom);
   Default_Caption_Side : constant Caption_Side_Value := Caption_Top;

   --  overflow-wrap (CSS Text 3, 5.5): whether a line may break inside a
   --  run that fits none; Anywhere counts those breaks in a min-content
   --  width.
   type Overflow_Wrap_Value is (Wrap_Normal, Wrap_Break_Word, Wrap_Anywhere);
   Default_Overflow_Wrap : constant Overflow_Wrap_Value := Wrap_Normal;

   --  border-spacing (CSS 2.1 17.6.1): a list of the lengths across and
   --  down, one when they are equal, in stroke-dasharray's store, so a
   --  spacing the store refuses is none.
   Default_Border_Spacing : constant Dash_Array_Id := No_Dashes;

   -------------------------------------------------
   -- Flexbox Layout
   -------------------------------------------------

   type Flex_Direction_Value is (Row, Row_Reverse, Column, Column_Reverse);
   type Flex_Wrap_Value is (No_Wrap, Wrap, Wrap_Reverse);

   --  Normal, the initial value but for Align_Self, is what the layout
   --  mode makes it (CSS Box Alignment 3): a flex container packs its
   --  items at the start and stretches its lines and items. What flex
   --  itself lays out is a range of each (Adi.Layout_Util). Self_Start
   --  and Self_End are the sides the item's own direction starts and
   --  ends at.
   type Justify_Content_Value is (
      Normal, Stretch, Justify_Left, Justify_Right, Flex_Start, Flex_End, Center,
      Space_Between, Space_Around, Space_Evenly
   );

   type Align_Items_Value is (
      Normal, Self_Start, Self_End, Flex_Start, Flex_End, Center, Baseline, Stretch
   );

   type Align_Self_Value is (
      Normal, Auto, Self_Start, Self_End, Flex_Start, Flex_End, Center, Baseline, Stretch
   );

   type Align_Content_Value is (
      Normal, Flex_Start, Flex_End, Center,
      Space_Between, Space_Around, Space_Evenly, Stretch
   );

   Default_Flex_Direction  : constant Flex_Direction_Value := Row;
   Default_Flex_Wrap       : constant Flex_Wrap_Value := No_Wrap;
   Default_Justify_Content : constant Justify_Content_Value := Normal;
   Default_Align_Items     : constant Align_Items_Value := Normal;
   Default_Align_Self      : constant Align_Self_Value := Auto;
   Default_Align_Content   : constant Align_Content_Value := Normal;

   --  justify-items and justify-self (CSS Box Alignment 3 6.2, 6.3),
   --  which grids read (docs/css_styling.md). flex-start is
   --  Justify_Start, flex-end Justify_End, first baseline
   --  Justify_Baseline; safe and unsafe are read and not kept. Auto is
   --  justify-self's alone, the legacy forms justify-items'.
   type Justify_Value is (
      Justify_Auto, Justify_Normal, Justify_Stretch,
      Justify_Baseline, Justify_Last_Baseline,
      Justify_Start, Justify_End, Justify_Self_Start, Justify_Self_End,
      Justify_Center, Justify_Left, Justify_Right,
      Justify_Legacy, Justify_Legacy_Left, Justify_Legacy_Right, Justify_Legacy_Center
   );

   Default_Justify_Items : constant Justify_Value := Justify_Legacy;
   Default_Justify_Self  : constant Justify_Value := Justify_Auto;

   -- Flex item properties
   type Flex_Grow_Value is new Float range 0.0 .. Float'Last;
   type Flex_Shrink_Value is new Float range 0.0 .. Float'Last;

   Default_Flex_Grow   : constant Flex_Grow_Value := 0.0;
   Default_Flex_Shrink : constant Flex_Shrink_Value := 1.0;

   -- Flex basis
   type Flex_Basis_Kind is (Auto, Content, Fixed);

   type Flex_Basis_Value (Kind : Flex_Basis_Kind := Auto) is record
      case Kind is
         when Auto | Content => null;
         when Fixed => Size : Length_Value := Zero_Length;
      end case;
   end record;

   function Basis (L : Length_Value) return Flex_Basis_Value is
      ((Kind => Fixed, Size => L));

   Auto_Basis    : constant Flex_Basis_Value := (Kind => Auto);
   Content_Basis : constant Flex_Basis_Value := (Kind => Content);

   Default_Flex_Basis : constant Flex_Basis_Value := Auto_Basis;

   -- Gap (row-gap, column-gap)
   type Gap_Kind is (Gap_Uniform, Gap_Separate);

   --  Gap_Separate records which axes the style actually named. Both
   --  longhands write this one field, so the cascade has to tell an axis
   --  that was set to zero from one that was never mentioned — otherwise
   --  a rule saying only `row-gap` would wipe an inherited column gap.
   --
   --  Named-or-not is the whole of what the flags carry: an axis has no
   --  cleared state of its own, that being a state of the Opt_Gap
   --  wrapping the value. So `gap` clears on both axes at once, and a
   --  rule set that would name one axis set beside the other cleared
   --  carries the set axis with the other reading as unnamed. The two
   --  resolve alike, Default_Gap being zero on both axes, which is what
   --  keeps that sound; Adi.CSS_Styles' Rules_Of holds the reasoning
   --  and style_handle_test pins it.
   type Gap_Value (Kind : Gap_Kind := Gap_Uniform) is record
      case Kind is
         when Gap_Uniform  => All_Gap : Length_Value := Zero_Length;
         when Gap_Separate =>
            Row_Gap, Column_Gap : Length_Value := Zero_Length;
            Has_Row, Has_Column : Boolean := True;
      end case;
   end record;

   function Gap (All_L : Length_Value) return Gap_Value is
      ((Kind => Gap_Uniform, All_Gap => All_L));
   function Gap (Row_G, Column_G : Length_Value) return Gap_Value is
      ((Kind => Gap_Separate, Row_Gap => Row_G, Column_Gap => Column_G,
        Has_Row => True, Has_Column => True));

   --  One axis only, as `row-gap` / `column-gap` express it.
   function Gap_Row (L : Length_Value) return Gap_Value is
      ((Kind => Gap_Separate, Row_Gap => L, Column_Gap => Zero_Length,
        Has_Row => True, Has_Column => False));
   function Gap_Column (L : Length_Value) return Gap_Value is
      ((Kind => Gap_Separate, Row_Gap => Zero_Length, Column_Gap => L,
        Has_Row => False, Has_Column => True));

   --  Axis-wise override: each axis Override names wins, the other keeps
   --  what Base had. Used both within a rule and across the cascade.
   function Overlay (Base, Override : Gap_Value) return Gap_Value;

   Default_Gap : constant Gap_Value := Gap (Zero_Length);

   -- Order
   type Order_Value is new Integer;
   Default_Order : constant Order_Value := 0;

   -- Grid container/item properties
   type Grid_Columns_Value is new Natural;
   type Grid_Rows_Value is new Natural;
   type Grid_Column_Value is new Natural;
   type Grid_Row_Value is new Natural;
   type Grid_Column_Span_Value is new Natural range 1 .. Natural'Last;
   type Grid_Row_Span_Value is new Natural range 1 .. Natural'Last;

   Default_Grid_Columns : constant Grid_Columns_Value := 0;  -- 0 => none
   Default_Grid_Rows : constant Grid_Rows_Value := 0;  -- 0 => auto
   Default_Grid_Column : constant Grid_Column_Value := 0; -- 0 => auto
   Default_Grid_Row : constant Grid_Row_Value := 0;       -- 0 => auto
   Default_Grid_Column_Span : constant Grid_Column_Span_Value := 1;
   Default_Grid_Row_Span : constant Grid_Row_Span_Value := 1;
   --  A column span that reaches the last line, as an end line of -1
   --  does: layout cuts every span at the columns there are.
   Grid_Span_To_End : constant Grid_Column_Span_Value := 4096;

   --  grid-template-areas, as its normal form (Adi.Grid_Areas), and an
   --  item's grid-area name. None is the empty text.
   type Grid_Areas_Value is record
      Template : CSS_Text_Id := No_CSS_Text;
   end record;
   type Grid_Area_Value is record
      Name : CSS_Text_Id := No_CSS_Text;
   end record;
   No_Grid_Areas : constant Grid_Areas_Value := (others => <>);
   No_Grid_Area  : constant Grid_Area_Value := (others => <>);

   --  A template in the normal form, and a name; "", or text past
   --  Max_CSS_Text_Length, answers none.
   function Grid_Areas (Normal : String) return Grid_Areas_Value;
   function Grid_Area (Name : String) return Grid_Area_Value;
   function Text_Of (V : Grid_Areas_Value) return String;
   function Text_Of (V : Grid_Area_Value) return String;

   --  The names a track list gives its lines (CSS Grid 7.2.2), in
   --  Adi.Grid_Lines' normal form. None is the empty text.
   type Grid_Line_Names_Value is record
      Names : CSS_Text_Id := No_CSS_Text;
   end record;
   No_Line_Names : constant Grid_Line_Names_Value := (others => <>);

   --  Normal interned as given, "" answering none. Adi.Grid_Lines makes
   --  the normal form and reads text that is not one as no names.
   function Line_Names (Normal : String) return Grid_Line_Names_Value;
   function Text_Of (V : Grid_Line_Names_Value) return String;

   --  One <grid-line> (CSS Grid 8.3): auto, all three at their
   --  defaults; a line by Number (negative counts from the end) and
   --  Name; or, with Span, a span of Number lines or of Number lines
   --  named Name.
   type Grid_Line_Value is record
      Number : Integer     := 0;
      Name   : CSS_Text_Id := No_CSS_Text;
      Span   : Boolean     := False;
   end record;
   Auto_Grid_Line : constant Grid_Line_Value := (others => <>);

   function Grid_Line
     (Number : Integer := 0; Name : String := ""; Span : Boolean := False)
      return Grid_Line_Value;

   --  The four placement longhands in grid-area's order; each is the
   --  slot part at its position.
   type Grid_Line_Edge is
     (Row_Start_Line, Column_Start_Line, Row_End_Line, Column_End_Line);

   --  Unnamed leaves the longhand to the numeric fields (Grid_Column,
   --  Grid_Column_Span, ...); Cleared is named as initial, auto.
   type Grid_Line_State is (Line_Unnamed, Line_Cleared, Line_Named);

   type Grid_Line_Entry is record
      State : Grid_Line_State := Line_Unnamed;
      Line  : Grid_Line_Value := Auto_Grid_Line;
   end record;

   type Grid_Line_Set is array (Grid_Line_Edge) of Grid_Line_Entry;

   Unnamed_Lines : constant Grid_Line_Set := [others => (others => <>)];

   --  An item's four lines as a handle into a store the body holds, on
   --  the terms of Paint_Id (compared across stores by Lines_Of).
   --  No_Grid_Lines is Unnamed_Lines.
   type Grid_Lines_Id is new Natural;

   No_Grid_Lines : constant Grid_Lines_Id := 0;

   --  Limits. Listed in docs/limits.md.

   --  Sets the store holds, some 4 MB. A new set past it answers
   --  No_Grid_Lines, so all four of the item's lines read as unnamed and
   --  it is placed by its numeric fields; the first refusal is reported
   --  through Adi.Log. A set already held is still found.
   Max_Grid_Line_Sets : constant := 65_536;

   --  Lines a rule set's slot holds in a store: those naming a line, or
   --  a number past Inline_Line_Number. A line without a name within it
   --  sits in the reference. Past it a new line is refused (Line_Fits):
   --  Adi.CSS_Parser drops the declaration and reports it, the composer
   --  names nothing, and Intern answers auto, the first time reported.
   Max_Grid_Line_Values : constant := 65_536;

   --  The magnitude a line's number sits in a reference within.
   Inline_Line_Number : constant := 2 ** 29 - 1;

   --  Whether Intern keeps V: a reference holds it, the store holds it,
   --  or the store has room for it.
   function Line_Fits (V : Grid_Line_Value) return Boolean;

   function Grid_Lines (Set : Grid_Line_Set) return Grid_Lines_Id;
   function Lines_Of (Id : Grid_Lines_Id) return Grid_Line_Set;

   --  grid-area naming Area: its four lines name it (CSS Grid 8.4);
   --  No_Grid_Area sets all four auto.
   function Area_Lines (Area : Grid_Area_Value) return Grid_Line_Set;

   function Interned_Grid_Line_Sets return Natural;
   function Interned_Grid_Line_Values return Natural;

   --  Grid tracks (CSS Grid 7.2). A track is a size, a minmax() or a
   --  fit-content(), and holds what that form takes and nothing else.

   --  A length, percentage or calc(). Not negative as written; what a
   --  calc() comes to is held to zero where it is resolved.
   subtype Track_Length is Length_Value
     with Dynamic_Predicate =>
       Track_Length.Unit = Calc or else Track_Length.Amount >= 0.0;

   subtype Flex_Factor is Float range 0.0 .. Float'Last;

   type Track_Size_Kind is
     (By_Length, By_Auto, By_Min_Content, By_Max_Content, By_Flex);

   --  A minimum is never flexible.
   subtype Track_Min_Kind is Track_Size_Kind range By_Length .. By_Max_Content;

   type Track_Min (Kind : Track_Min_Kind := By_Auto) is record
      case Kind is
         when By_Length                => Length : Track_Length := Zero_Length;
         when By_Auto .. By_Max_Content => null;
      end case;
   end record;

   type Track_Max (Kind : Track_Size_Kind := By_Auto) is record
      case Kind is
         when By_Length                => Length : Track_Length := Zero_Length;
         when By_Auto .. By_Max_Content => null;
         when By_Flex                  => Factor : Flex_Factor := 1.0;
      end case;
   end record;

   --  Every <track-size> but fit-content() is the minmax() it stands for
   --  (CSS Grid 7.2): 100px is minmax(100px, 100px), 1fr minmax(auto, 1fr)
   --  and auto minmax(auto, auto).
   type Grid_Track_Form is (Track_Minmax, Track_Fit_Content);

   type Grid_Track (Form : Grid_Track_Form := Track_Minmax) is record
      case Form is
         when Track_Minmax      => Min   : Track_Min;
                                   Max   : Track_Max;
         when Track_Fit_Content => Limit : Track_Length := Zero_Length;
      end case;
   end record;

   Auto_Track        : constant Grid_Track := (others => <>);
   Min_Content_Track : constant Grid_Track :=
     (Track_Minmax, (Kind => By_Min_Content), (Kind => By_Min_Content));
   Max_Content_Track : constant Grid_Track :=
     (Track_Minmax, (Kind => By_Max_Content), (Kind => By_Max_Content));

   function Length_Track (L : Track_Length) return Grid_Track is
     ((Track_Minmax, (By_Length, L), (By_Length, L)));
   function Fr_Track (Factor : Flex_Factor) return Grid_Track is
     ((Track_Minmax, (Kind => By_Auto), (By_Flex, Factor)));
   function Minmax_Track (Min : Track_Min; Max : Track_Max) return Grid_Track is
     ((Track_Minmax, Min, Max));
   function Fit_Content_Track (Limit : Track_Length) return Grid_Track is
     ((Track_Fit_Content, Limit));

   --  CSS's <fixed-size>, what a list with an auto-repeat is made of.
   function Is_Fixed (T : Grid_Track) return Boolean is
     (case T.Form is
         when Track_Minmax      => T.Min.Kind = By_Length or else T.Max.Kind = By_Length,
         when Track_Fit_Content => False);

   Max_Grid_Tracks : constant := 16;

   subtype Grid_Track_Count is Natural range 0 .. Max_Grid_Tracks;
   subtype Grid_Track_Index is Grid_Track_Count range 1 .. Max_Grid_Tracks;

   type Grid_Track_Array is array (Positive range <>) of Grid_Track;

   --  repeat(auto-fill, ...) or repeat(auto-fit, ...), the one a list
   --  may hold: tracks First .. Last of the list are its pattern, written
   --  once, and Names the names of the pattern's own lines, numbered
   --  from 1.
   type Auto_Repeat_Kind is (No_Auto_Repeat, Auto_Fill, Auto_Fit);

   type Auto_Repeat (Kind : Auto_Repeat_Kind := No_Auto_Repeat) is record
      case Kind is
         when No_Auto_Repeat       => null;
         when Auto_Fill | Auto_Fit =>
            First, Last : Grid_Track_Index      := 1;
            Names       : Grid_Line_Names_Value := No_Line_Names;
      end case;
   end record;

   --  The tracks of grid-template-columns, grid-template-rows,
   --  grid-auto-columns or grid-auto-rows. No tracks is the initial
   --  value: none for a template, auto for the others, which name no line
   --  and hold no auto-repeat. A template's Grid_Columns or
   --  Grid_Rows counts only where its list holds no tracks: one written
   --  as a count alone, or past Max_Grid_Tracks.
   type Grid_Track_List is record
      Count  : Grid_Track_Count      := 0;
      --  The names of lines 1 .. Count + 1, as written outside the
      --  auto-repeat.
      Names  : Grid_Line_Names_Value := No_Line_Names;
      Repeat : Auto_Repeat;
      Tracks : Grid_Track_Array (Grid_Track_Index);
   end record;

   Default_Grid_Track_List : constant Grid_Track_List := (others => <>);

   function Track_List
     (Tracks : Grid_Track_Array;
      Names  : Grid_Line_Names_Value := No_Line_Names;
      Repeat : Auto_Repeat           := (Kind => No_Auto_Repeat)) return Grid_Track_List
   with Pre => Tracks'Length <= Max_Grid_Tracks;

   --  Whether List's auto-repeat, if any, lies within its tracks and
   --  stands beside fixed ones only (CSS Grid 7.2.3.2).
   function Is_Valid (List : Grid_Track_List) return Boolean is
     (List.Repeat.Kind = No_Auto_Repeat
      or else (List.Repeat.First <= List.Repeat.Last
               and then List.Repeat.Last <= List.Count
               and then (for all I in 1 .. List.Count => Is_Fixed (List.Tracks (I)))));

   --  A track list as a handle into the store Tracks_Id fills, on the
   --  terms of Grid_Lines_Id (compared across stores by Tracks_Of):
   --  equal lists share one handle. No_Grid_Tracks is
   --  Default_Grid_Track_List.
   type Grid_Tracks_Id is new Natural;

   No_Grid_Tracks : constant Grid_Tracks_Id := 0;

   function Tracks_Id (List : Grid_Track_List) return Grid_Tracks_Id
   with Pre => Is_Valid (List);
   function Tracks_Of (Id : Grid_Tracks_Id) return Grid_Track_List;

   --  grid-auto-flow (CSS Grid 7.7).
   type Grid_Auto_Flow_Value is
     (Flow_Row, Flow_Column, Flow_Row_Dense, Flow_Column_Dense);

   Default_Grid_Auto_Flow : constant Grid_Auto_Flow_Value := Flow_Row;

   -------------------------------------------------
   -- Display
   -------------------------------------------------

   --  Flow_Root, Table, Inline_Table, Table_Caption and Display_Contents
   --  are laid out by the HTML view, Inline_Table as a block for now; a
   --  widget stylesheet refuses them, and a widget given one is a block.
   --  Flow_Root is a block that holds a block formatting context of its
   --  own (CSS Display 3 2.3).
   type Display_Value is (
      Display_None, Block, Flow_Root, Inline, Inline_Block,
      Flex, Inline_Flex, Grid, Inline_Grid, Table, Inline_Table, Table_Caption,
      Display_Contents
   );

   Default_Display : constant Display_Value := Block;

   -------------------------------------------------
   -- Position
   -------------------------------------------------

   type Position_Value is (Static, Relative, Absolute, Fixed, Sticky);

   Default_Position : constant Position_Value := Static;

   --  z-index (CSS 2.1 9.9.1): auto, or the stack level a positioned box
   --  or a flex or grid item paints at in its stacking context. The
   --  lowest value stands for auto, so the lowest level is one above it.
   type Z_Index_Value is new Integer;

   Auto_Z_Index    : constant Z_Index_Value := Z_Index_Value'First;
   Default_Z_Index : constant Z_Index_Value := Auto_Z_Index;

   --  Level as a stack level, the lowest saturating to one above auto.
   function Z_Level (Level : Integer) return Z_Index_Value is
     (Z_Index_Value (Integer'Max (Level, Integer'First + 1)));

   -------------------------------------------------
   -- Optional wrappers with defaults
   -------------------------------------------------

   package Opt_Text_Color    is new Optional_Values (Color_Value, Default_Color);
   package Opt_Bg_Color      is new Optional_Values (Color_Value, Default_Background);
   package Opt_Bg_Image      is new Optional_Values (Background_Image_Value, Default_Background_Image);
   package Opt_Size          is new Optional_Values (Size_Value, Default_Size);
   package Opt_Box_Sizing    is new Optional_Values (Box_Sizing_Value, Default_Box_Sizing);
   package Opt_Font_Size     is new Optional_Values (Length_Value, Default_Font_Size);
   package Opt_Display       is new Optional_Values (Display_Value, Default_Display);
   package Opt_Position      is new Optional_Values (Position_Value, Default_Position);
   package Opt_Top    is new Optional_Values (Inset_Value, Default_Inset);
   package Opt_Right  is new Optional_Values (Inset_Value, Default_Inset);
   package Opt_Bottom is new Optional_Values (Inset_Value, Default_Inset);
   package Opt_Left   is new Optional_Values (Inset_Value, Default_Inset);
   package Opt_Flex_Dir      is new Optional_Values (Flex_Direction_Value, Default_Flex_Direction);
   package Opt_Flex_Wrap     is new Optional_Values (Flex_Wrap_Value, Default_Flex_Wrap);
   package Opt_Justify       is new Optional_Values (Justify_Content_Value, Default_Justify_Content);
   package Opt_Align_Items   is new Optional_Values (Align_Items_Value, Default_Align_Items);
   package Opt_Align_Self    is new Optional_Values (Align_Self_Value, Default_Align_Self);
   package Opt_Align_Content is new Optional_Values (Align_Content_Value, Default_Align_Content);
   package Opt_Justify_Items is new Optional_Values (Justify_Value, Default_Justify_Items);
   package Opt_Justify_Self  is new Optional_Values (Justify_Value, Default_Justify_Self);
   package Opt_Flex_Grow     is new Optional_Values (Flex_Grow_Value, Default_Flex_Grow);
   package Opt_Flex_Shrink   is new Optional_Values (Flex_Shrink_Value, Default_Flex_Shrink);
   package Opt_Flex_Basis    is new Optional_Values (Flex_Basis_Value, Default_Flex_Basis);
   package Opt_Gap           is new Optional_Values (Gap_Value, Default_Gap);
   package Opt_Order         is new Optional_Values (Order_Value, Default_Order);
   package Opt_Grid_Cols     is new Optional_Values (Grid_Columns_Value, Default_Grid_Columns);
   package Opt_Grid_Tracks   is new Optional_Values (Grid_Tracks_Id, No_Grid_Tracks);
   package Opt_Grid_Rows     is new Optional_Values (Grid_Rows_Value, Default_Grid_Rows);
   package Opt_Grid_Column   is new Optional_Values (Grid_Column_Value, Default_Grid_Column);
   package Opt_Grid_Row      is new Optional_Values (Grid_Row_Value, Default_Grid_Row);
   package Opt_Grid_Col_Span is new Optional_Values (Grid_Column_Span_Value, Default_Grid_Column_Span);
   package Opt_Grid_Row_Span is new Optional_Values (Grid_Row_Span_Value, Default_Grid_Row_Span);
   package Opt_Grid_Areas    is new Optional_Values (Grid_Areas_Value, No_Grid_Areas);
   package Opt_Grid_Area     is new Optional_Values (Grid_Area_Value, No_Grid_Area);
   package Opt_Grid_Flow     is new Optional_Values (Grid_Auto_Flow_Value, Default_Grid_Auto_Flow);
   package Opt_Grid_Lines    is new Optional_Values (Grid_Lines_Id, No_Grid_Lines);

   package Opt_Text_Align    is new Optional_Values (Text_Align_Value, Default_Text_Align);
   package Opt_Vertical_Align is new Optional_Values (Vertical_Align_Value, Default_Vertical_Align);
   package Opt_Object_Fit    is new Optional_Values (Object_Fit_Value, Default_Object_Fit);
   package Opt_Object_Pos    is new Optional_Values (Object_Position_Value, Default_Object_Position);
   package Opt_Opacity       is new Optional_Values (Opacity_Value, Default_Opacity);
   package Opt_Overflow      is new Optional_Values (Overflow_Value, Default_Overflow);
   package Opt_Box_Shadow    is new Optional_Values (Box_Shadow_Value, Default_Box_Shadow);
   package Opt_Cursor        is new Optional_Values (Cursor_Value, Default_Cursor);
   package Opt_Visibility    is new Optional_Values (Visibility_Value, Default_Visibility);
   package Opt_Float         is new Optional_Values (Float_Kind, Default_Float);
   package Opt_Clear         is new Optional_Values (Clear_Kind, Default_Clear);
   package Opt_Content       is new Optional_Values (Content_Value, Default_Content);
   package Opt_Mask_Size     is new Optional_Values (Mask_Size_Value, Default_Mask_Size);
   package Opt_Mask_Pos      is new Optional_Values (Object_Position_Value, Default_Mask_Position);

     package Opt_Font_Family     is new Optional_Values (Font_Family_Value, Default_Font_Family);
     package Opt_Font renames Opt_Font_Family;
     package Opt_Font_Weight     is new Optional_Values (Font_Weight_Value, Default_Font_Weight);
     package Opt_Font_Style      is new Optional_Values (Font_Style_Value, Default_Font_Style);
     package Opt_Text_Decoration is new Optional_Values (Text_Decoration_Value, Default_Text_Decoration);
     package Opt_List_Style_Type is new Optional_Values (List_Style_Type_Value, Default_List_Style_Type);
     package Opt_List_Style_Image is new Optional_Values (List_Style_Image_Value, No_List_Image);
     package Opt_List_Style_Position is new Optional_Values (List_Style_Position_Value, Default_List_Style_Position);
     package Opt_White_Space     is new Optional_Values (White_Space_Value, Default_White_Space);
     package Opt_Direction       is new Optional_Values (Direction_Value, Default_Direction);
     package Opt_Unicode_Bidi    is new Optional_Values (Unicode_Bidi_Value, Default_Unicode_Bidi);
     package Opt_Text_Overflow   is new Optional_Values (Text_Overflow_Value, Default_Text_Overflow);
     package Opt_Line_Height     is new Optional_Values (Line_Height_Value, Default_Line_Height);
     package Opt_Text_Wrap_Mode  is new Optional_Values (Text_Wrap_Mode_Value, Default_Text_Wrap_Mode);
    package Opt_Transition      is new Optional_Values (Transition_Spec, Default_Transition);

   package Opt_Outline_Width  is new Optional_Values (Length_Value, Medium_Width);
   package Opt_Outline_Color  is new Optional_Values (Color_Value, Default_Outline_Color);
   package Opt_Outline_Style  is new Optional_Values (Outline_Style_Kind, Default_Outline_Style);
   package Opt_Outline_Offset is new Optional_Values (Length_Value, Default_Outline_Offset);

   package Opt_Fill            is new Optional_Values (Paint_Id, Default_Fill);
   package Opt_Stroke          is new Optional_Values (Paint_Id, Default_Stroke);
   package Opt_Stroke_Width    is new Optional_Values (Length_Value, Default_Stroke_Width);
   package Opt_Fill_Opacity    is new Optional_Values (Opacity_Value, Default_Paint_Opacity);
   package Opt_Stroke_Opacity  is new Optional_Values (Opacity_Value, Default_Paint_Opacity);
   package Opt_Fill_Rule       is new Optional_Values (Fill_Rule_Value, Default_Fill_Rule);
   package Opt_Stroke_Linecap  is new Optional_Values (Stroke_Linecap_Value, Default_Stroke_Linecap);
   package Opt_Stroke_Linejoin is new Optional_Values (Stroke_Linejoin_Value, Default_Stroke_Linejoin);
   package Opt_Stroke_Dasharray is new Optional_Values (Dash_Array_Id, Default_Stroke_Dasharray);
   package Opt_Stroke_Dashoffset is new Optional_Values (Length_Value, Default_Stroke_Dashoffset);
   package Opt_Stroke_Miterlimit is new Optional_Values (Miter_Limit_Value, Default_Stroke_Miterlimit);
   package Opt_Border_Collapse is new Optional_Values (Border_Collapse_Value, Default_Border_Collapse);
   package Opt_Caption_Side is new Optional_Values (Caption_Side_Value, Default_Caption_Side);
   package Opt_Border_Spacing is new Optional_Values (Dash_Array_Id, Default_Border_Spacing);
   package Opt_Z_Index is new Optional_Values (Z_Index_Value, Default_Z_Index);

   -------------------------------------------------
   -- Per-side rule values
   -------------------------------------------------

   --  In CSS the four sides of a box-model group are four independent
   --  properties, so each side carries its own optional and the cascade
   --  merges them one by one: `padding-top` in a later rule leaves the
   --  other three sides to whatever an earlier rule set. Only the rules
   --  are split this way; Resolved_Style still holds one concrete value
   --  per group.

   package Opt_Length     is new Optional_Values (Length_Value, Zero_Length);
   package Opt_Edge_Color is new Optional_Values (Color_Value, Default_Border_Color);
   package Opt_Edge_Style is new Optional_Values (Border_Style_Kind, None_Style);
   package Opt_Margin     is new Optional_Values (Margin_Value, Default_Margin);

   type Opt_Edge_Lengths   is array (Edge)   of Opt_Length.Optional;
   type Opt_Edge_Colors    is array (Edge)   of Opt_Edge_Color.Optional;
   type Opt_Edge_Styles    is array (Edge)   of Opt_Edge_Style.Optional;
   type Opt_Corner_Lengths is array (Corner) of Opt_Length.Optional;
   type Opt_Margin_Sides   is array (Edge)   of Opt_Margin.Optional;

   Unset_Edge_Lengths   : constant Opt_Edge_Lengths   := [others => Opt_Length.Unset];
   Unset_Edge_Colors    : constant Opt_Edge_Colors    := [others => Opt_Edge_Color.Unset];
   Unset_Edge_Styles    : constant Opt_Edge_Styles    := [others => Opt_Edge_Style.Unset];
   Unset_Corner_Lengths : constant Opt_Corner_Lengths := [others => Opt_Length.Unset];
   Unset_Margin_Sides   : constant Opt_Margin_Sides   := [others => Opt_Margin.Unset];

   function Merge (Base, Override : Opt_Edge_Lengths) return Opt_Edge_Lengths is
     ([for E in Edge => Opt_Length.Merge (Base (E), Override (E))]);
   function Merge (Base, Override : Opt_Edge_Colors) return Opt_Edge_Colors is
     ([for E in Edge => Opt_Edge_Color.Merge (Base (E), Override (E))]);
   function Merge (Base, Override : Opt_Edge_Styles) return Opt_Edge_Styles is
     ([for E in Edge => Opt_Edge_Style.Merge (Base (E), Override (E))]);
   function Merge (Base, Override : Opt_Corner_Lengths) return Opt_Corner_Lengths is
     ([for C in Corner => Opt_Length.Merge (Base (C), Override (C))]);
   function Merge (Base, Override : Opt_Margin_Sides) return Opt_Margin_Sides is
     ([for E in Edge => Opt_Margin.Merge (Base (E), Override (E))]);

   function To_Box           (O : Opt_Edge_Lengths)   return CSS_Box_Value;
   --  The computed widths: 0 where Styles resolves to none or hidden,
   --  else the width given, else Medium_Width.
   function To_Border_Width
     (O : Opt_Edge_Lengths; Styles : Opt_Edge_Styles) return Border_Width_Value;
   function To_Border_Color  (O : Opt_Edge_Colors)    return Border_Color_Value;
   function To_Border_Style  (O : Opt_Edge_Styles)    return Border_Style_Value;
   function To_Border_Radius (O : Opt_Corner_Lengths) return Border_Radius_Value;
   function To_Margin        (O : Opt_Margin_Sides)   return Margin_Sides;

   -------------------------------------------------
   -- Value hashing
   -------------------------------------------------

   --  Hash steps over the value types above, shared by the stores that
   --  key on them: the rule-set store below and Adi.Resolved_Styles.
   --  Every variant component is reached through its discriminant, so
   --  an inactive arm's bytes stay unread, which is what lets these
   --  agree with predefined equality.
   package Value_Hash is

      use type Ada.Containers.Hash_Type;

      subtype Digest is Ada.Containers.Hash_Type;

      Seed : constant Digest := 16#811C_9DC5#;

      function Mix (H, V : Digest) return Digest is (H * 16#0100_0193# xor V);

      --  A float in a fixed-point key. The bound keeps the scaled value
      --  inside a 32-bit Integer, so a build whose Integer is 32 bits
      --  answers as this one does; a magnitude past it, and a NaN, fold
      --  to one key each and cost a bucket probe.
      function Num (F : Float) return Digest is
        (if F /= F then 0
         elsif abs F >= 1.0E6 then 999_983
         else Digest (Integer (Float'Truncation (F * 256.0)) mod 2 ** 24));

      function Add (H : Digest; L : Length_Value) return Digest;
      function Add (H : Digest; C : Color_Value) return Digest;
      function Add (H : Digest; S : Size_Value) return Digest;
      function Add (H : Digest; I : Inset_Value) return Digest;
      function Add (H : Digest; M : Margin_Value) return Digest;
      function Add (H : Digest; B : CSS_Box_Value) return Digest;
      function Add (H : Digest; W : Border_Width_Value) return Digest;
      function Add (H : Digest; C : Border_Color_Value) return Digest;
      function Add (H : Digest; R : Border_Radius_Value) return Digest;
      function Add (H : Digest; S : Border_Style_Value) return Digest;
      function Add (H : Digest; G : Gap_Value) return Digest;
      function Add (H : Digest; L : Line_Height_Value) return Digest;
      function Add (H : Digest; F : Flex_Basis_Value) return Digest;
      function Add (H : Digest; S : Box_Shadow_Value) return Digest;
      function Add (H : Digest; P : Object_Position_Value) return Digest;
      function Add (H : Digest; T : Transition_Spec) return Digest;
      function Add (H : Digest; B : Background_Image_Value) return Digest;
      function Add (H : Digest; F : Font_Family_Value) return Digest;
      function Add (H : Digest; L : List_Style_Type_Value) return Digest;
      function Add (H : Digest; L : List_Style_Image_Value) return Digest;
      function Add (H : Digest; C : Content_Value) return Digest;
      function Add (H : Digest; M : Mask_Size_Value) return Digest;
      function Add (H : Digest; G : Grid_Track_List) return Digest;
      function Add (H : Digest; L : Grid_Line_Value) return Digest;
      function Add (H : Digest; L : Grid_Line_Set) return Digest;
      function Add (H : Digest; P : Paint_Value) return Digest;

   end Value_Hash;

   -------------------------------------------------
   -- Style Rules Record
   -------------------------------------------------

   type Style_Rules is record
      -- Colors
      Color            : Opt_Text_Color.Optional   := Opt_Text_Color.Unset;
      Background_Color : Opt_Bg_Color.Optional     := Opt_Bg_Color.Unset;
      Background_Image : Opt_Bg_Image.Optional     := Opt_Bg_Image.Unset;

      -- Border
      Border_Radius    : Opt_Corner_Lengths        := Unset_Corner_Lengths;
      Border_Width     : Opt_Edge_Lengths          := Unset_Edge_Lengths;
      Border_Color     : Opt_Edge_Colors           := Unset_Edge_Colors;
      Border_Style     : Opt_Edge_Styles           := Unset_Edge_Styles;

      -- Outline
      Outline_Width    : Opt_Outline_Width.Optional  := Opt_Outline_Width.Unset;
      Outline_Color    : Opt_Outline_Color.Optional  := Opt_Outline_Color.Unset;
      Outline_Style    : Opt_Outline_Style.Optional  := Opt_Outline_Style.Unset;
      --  Here in what would be alignment padding before the next field.
      Cursor           : Opt_Cursor.Optional         := Opt_Cursor.Unset;
      Outline_Offset   : Opt_Outline_Offset.Optional := Opt_Outline_Offset.Unset;

      -- Spacing
      Padding          : Opt_Edge_Lengths          := Unset_Edge_Lengths;
      Margin           : Opt_Margin_Sides          := Unset_Margin_Sides;

      -- Sizing
      Width            : Opt_Size.Optional         := Opt_Size.Unset;
      Height           : Opt_Size.Optional         := Opt_Size.Unset;
      Min_Width        : Opt_Size.Optional         := Opt_Size.Unset;
      Max_Width        : Opt_Size.Optional         := Opt_Size.Unset;
      Min_Height       : Opt_Size.Optional         := Opt_Size.Unset;
      Max_Height       : Opt_Size.Optional         := Opt_Size.Unset;

      -- Typography
      Font_Family      : Opt_Font.Optional            := Opt_Font.Unset;
      Font_Size        : Opt_Font_Size.Optional       := Opt_Font_Size.Unset;
      Font_Weight      : Opt_Font_Weight.Optional     := Opt_Font_Weight.Unset;
      Font_Style       : Opt_Font_Style.Optional      := Opt_Font_Style.Unset;
      Text_Align       : Opt_Text_Align.Optional      := Opt_Text_Align.Unset;
      Vertical_Align   : Opt_Vertical_Align.Optional  := Opt_Vertical_Align.Unset;
      Text_Decoration  : Opt_Text_Decoration.Optional := Opt_Text_Decoration.Unset;
      --  Here, and Stroke_Linejoin below, in what would be alignment
      --  padding before the next field.
      Border_Collapse  : Opt_Border_Collapse.Optional := Opt_Border_Collapse.Unset;
      List_Style_Type  : Opt_List_Style_Type.Optional := Opt_List_Style_Type.Unset;
      List_Style_Image : Opt_List_Style_Image.Optional := Opt_List_Style_Image.Unset;
      List_Style_Position : Opt_List_Style_Position.Optional := Opt_List_Style_Position.Unset;
      White_Space      : Opt_White_Space.Optional     := Opt_White_Space.Unset;
      Direction        : Opt_Direction.Optional       := Opt_Direction.Unset;
      Unicode_Bidi     : Opt_Unicode_Bidi.Optional    := Opt_Unicode_Bidi.Unset;
      Text_Overflow    : Opt_Text_Overflow.Optional   := Opt_Text_Overflow.Unset;
      Text_Wrap_Mode   : Opt_Text_Wrap_Mode.Optional  := Opt_Text_Wrap_Mode.Unset;
      Line_Height      : Opt_Line_Height.Optional     := Opt_Line_Height.Unset;

      -- Layout
      Display          : Opt_Display.Optional      := Opt_Display.Unset;
      Position         : Opt_Position.Optional     := Opt_Position.Unset;
      Top              : Opt_Top.Optional          := Opt_Top.Unset;
      Right            : Opt_Right.Optional        := Opt_Right.Unset;
      Bottom           : Opt_Bottom.Optional       := Opt_Bottom.Unset;
      Left             : Opt_Left.Optional         := Opt_Left.Unset;
      Overflow_X       : Opt_Overflow.Optional     := Opt_Overflow.Unset;
      Overflow_Y       : Opt_Overflow.Optional     := Opt_Overflow.Unset;
      Visibility       : Opt_Visibility.Optional   := Opt_Visibility.Unset;
      Float_Mode       : Opt_Float.Optional        := Opt_Float.Unset;
      Clear_Mode       : Opt_Clear.Optional        := Opt_Clear.Unset;
      Stroke_Linejoin  : Opt_Stroke_Linejoin.Optional := Opt_Stroke_Linejoin.Unset;
      Content          : Opt_Content.Optional      := Opt_Content.Unset;
      Mask_Image       : Opt_Bg_Image.Optional     := Opt_Bg_Image.Unset;
      Mask_Size        : Opt_Mask_Size.Optional    := Opt_Mask_Size.Unset;
      Mask_Position    : Opt_Mask_Pos.Optional     := Opt_Mask_Pos.Unset;

      -- Visual
      Opacity          : Opt_Opacity.Optional      := Opt_Opacity.Unset;
      Box_Shadow       : Opt_Box_Shadow.Optional   := Opt_Box_Shadow.Unset;

      -- Object/Image properties
      Object_Fit       : Opt_Object_Fit.Optional   := Opt_Object_Fit.Unset;
      --  Here, in what would be alignment padding before the next field.
      Box_Sizing       : Opt_Box_Sizing.Optional   := Opt_Box_Sizing.Unset;
      Object_Position  : Opt_Object_Pos.Optional   := Opt_Object_Pos.Unset;

      -- Flexbox Container
      Flex_Direction   : Opt_Flex_Dir.Optional     := Opt_Flex_Dir.Unset;
      Flex_Wrap        : Opt_Flex_Wrap.Optional    := Opt_Flex_Wrap.Unset;
      Justify_Content  : Opt_Justify.Optional      := Opt_Justify.Unset;
      Align_Items      : Opt_Align_Items.Optional  := Opt_Align_Items.Unset;
      Align_Content    : Opt_Align_Content.Optional := Opt_Align_Content.Unset;
      --  The next three, and Justify_Self below, sit in what would be
      --  alignment padding.
      Justify_Items    : Opt_Justify_Items.Optional := Opt_Justify_Items.Unset;
      Grid_Auto_Flow   : Opt_Grid_Flow.Optional    := Opt_Grid_Flow.Unset;
      Caption_Side     : Opt_Caption_Side.Optional := Opt_Caption_Side.Unset;
      Gap              : Opt_Gap.Optional          := Opt_Gap.Unset;
      Grid_Columns     : Opt_Grid_Cols.Optional    := Opt_Grid_Cols.Unset;
      Grid_Rows        : Opt_Grid_Rows.Optional    := Opt_Grid_Rows.Unset;
      Grid_Column_Tracks : Opt_Grid_Tracks.Optional := Opt_Grid_Tracks.Unset;
      Grid_Row_Tracks    : Opt_Grid_Tracks.Optional := Opt_Grid_Tracks.Unset;
      Grid_Auto_Columns  : Opt_Grid_Tracks.Optional := Opt_Grid_Tracks.Unset;
      Grid_Auto_Rows     : Opt_Grid_Tracks.Optional := Opt_Grid_Tracks.Unset;
      Grid_Template_Areas : Opt_Grid_Areas.Optional := Opt_Grid_Areas.Unset;

      -- Flexbox Item
      Align_Self       : Opt_Align_Self.Optional   := Opt_Align_Self.Unset;
      Justify_Self     : Opt_Justify_Self.Optional := Opt_Justify_Self.Unset;
      Flex_Grow        : Opt_Flex_Grow.Optional    := Opt_Flex_Grow.Unset;
      Flex_Shrink      : Opt_Flex_Shrink.Optional  := Opt_Flex_Shrink.Unset;
      Flex_Basis       : Opt_Flex_Basis.Optional   := Opt_Flex_Basis.Unset;
      Order            : Opt_Order.Optional        := Opt_Order.Unset;
      Grid_Column      : Opt_Grid_Column.Optional  := Opt_Grid_Column.Unset;
      Grid_Row         : Opt_Grid_Row.Optional     := Opt_Grid_Row.Unset;
      Grid_Column_Span : Opt_Grid_Col_Span.Optional := Opt_Grid_Col_Span.Unset;
      Grid_Row_Span    : Opt_Grid_Row_Span.Optional := Opt_Grid_Row_Span.Unset;
      --  The four placement longhands as lines, grid-area's parts.
      Grid_Lines       : Opt_Grid_Lines.Optional   := Opt_Grid_Lines.Unset;

      -- SVG painting
      Fill              : Opt_Fill.Optional              := Opt_Fill.Unset;
      Stroke            : Opt_Stroke.Optional            := Opt_Stroke.Unset;
      Stroke_Width      : Opt_Stroke_Width.Optional      := Opt_Stroke_Width.Unset;
      Fill_Opacity      : Opt_Fill_Opacity.Optional      := Opt_Fill_Opacity.Unset;
      Stroke_Opacity    : Opt_Stroke_Opacity.Optional    := Opt_Stroke_Opacity.Unset;
      Fill_Rule         : Opt_Fill_Rule.Optional         := Opt_Fill_Rule.Unset;
      Stroke_Linecap    : Opt_Stroke_Linecap.Optional    := Opt_Stroke_Linecap.Unset;
      Stroke_Dasharray  : Opt_Stroke_Dasharray.Optional  := Opt_Stroke_Dasharray.Unset;
      Stroke_Dashoffset : Opt_Stroke_Dashoffset.Optional := Opt_Stroke_Dashoffset.Unset;
      Stroke_Miterlimit : Opt_Stroke_Miterlimit.Optional := Opt_Stroke_Miterlimit.Unset;

      -- Stacking
      Z_Index           : Opt_Z_Index.Optional           := Opt_Z_Index.Unset;

      -- Tables
      Border_Spacing    : Opt_Border_Spacing.Optional    := Opt_Border_Spacing.Unset;

      -- Animation
      Transition       : Opt_Transition.Optional   := Opt_Transition.Unset;

   end record;

   Empty_Style : constant Style_Rules := (others => <>);

   function Merge (Base, Override : Style_Rules) return Style_Rules;

   -------------------------------------------------
   -- Interned rule sets
   -------------------------------------------------

   --  A rule set stored once and named by a four-byte handle. What the
   --  store holds is the slot list below -- the properties the rule set
   --  names and nothing else, eight bytes each -- so an entry costs the
   --  properties it carries rather than the 1,176 bytes of the record.
   --  Interning is canonical, so equal rule sets share one handle and
   --  comparing two handles compares two values. The store holds an
   --  entry for the life of the process.
   type Rules_Handle is private;

   --  What Empty_Style interns to.
   Empty_Rules : constant Rules_Handle;

   --  Equal rule sets hash equal; unequal ones may collide, which the
   --  store answers by comparing the values in a bucket.
   function Hash (S : Style_Rules) return Ada.Containers.Hash_Type;

   function Intern_Rules (S : Style_Rules) return Rules_Handle;

   function Rules_Of (H : Rules_Handle) return Style_Rules;

   --  The store index a handle carries, for a caller that keys on it.
   function Index (H : Rules_Handle) return Natural;

   --  Distinct rule sets the store holds, and the storage elements they
   --  occupy. Instrumentation a test reads.
   function Interned_Rule_Sets return Natural;
   function Interned_Rule_Bytes return Natural;

   -------------------------------------------------
   --  CSS property enumeration and inheritance
   -------------------------------------------------

   type CSS_Property is (
      --  Colors
      Prop_Color, Prop_Background_Color, Prop_Background_Image,
      --  Border
      Prop_Border_Radius, Prop_Border_Width, Prop_Border_Color, Prop_Border_Style,
      --  Outline
      Prop_Outline_Width, Prop_Outline_Color, Prop_Outline_Style, Prop_Outline_Offset,
      --  Spacing
      Prop_Padding, Prop_Margin,
      --  Sizing
      Prop_Width, Prop_Height,
      Prop_Min_Width, Prop_Max_Width, Prop_Min_Height, Prop_Max_Height,
      Prop_Box_Sizing,
      --  Typography
      Prop_Font_Family, Prop_Font_Size, Prop_Font_Weight, Prop_Font_Style,
      Prop_Text_Align, Prop_Vertical_Align, Prop_Text_Decoration,
      Prop_List_Style_Type, Prop_List_Style_Image, Prop_List_Style_Position,
      Prop_White_Space, Prop_Text_Overflow, Prop_Text_Wrap_Mode, Prop_Overflow_Wrap, Prop_Line_Height,
      Prop_Direction, Prop_Unicode_Bidi,
      --  Layout
      --  Prop_Overflow is shorthand metadata only (expands to both axes).
      Prop_Display, Prop_Position, Prop_Overflow, Prop_Overflow_X, Prop_Overflow_Y, Prop_Visibility,
      Prop_Float, Prop_Clear, Prop_Content,
      Prop_Mask_Image, Prop_Mask_Size, Prop_Mask_Position,
      Prop_Top, Prop_Right, Prop_Bottom, Prop_Left,
      --  Visual
      Prop_Opacity, Prop_Transform, Prop_Cursor, Prop_Box_Shadow,
      --  Object/Image
      Prop_Object_Fit, Prop_Object_Position,
      --  Flexbox Container
      Prop_Flex_Direction, Prop_Flex_Wrap, Prop_Justify_Content,
      Prop_Align_Items, Prop_Align_Content, Prop_Justify_Items, Prop_Gap,
      Prop_Grid_Columns, Prop_Grid_Rows, Prop_Grid_Template_Areas,
      Prop_Grid_Auto_Columns, Prop_Grid_Auto_Rows, Prop_Grid_Auto_Flow,
      --  Flexbox Item
      Prop_Align_Self, Prop_Justify_Self, Prop_Flex_Grow, Prop_Flex_Shrink, Prop_Flex_Basis,
      Prop_Order, Prop_Grid_Column, Prop_Grid_Row,
      Prop_Grid_Column_Span, Prop_Grid_Row_Span, Prop_Grid_Area,
      --  SVG painting
      Prop_Fill, Prop_Stroke, Prop_Stroke_Width,
      Prop_Fill_Opacity, Prop_Stroke_Opacity, Prop_Fill_Rule,
      Prop_Stroke_Linecap, Prop_Stroke_Linejoin, Prop_Stroke_Dasharray,
      Prop_Stroke_Dashoffset, Prop_Stroke_Miterlimit,
      --  Tables
      Prop_Border_Collapse, Prop_Border_Spacing, Prop_Caption_Side,
      --  Stacking
      Prop_Z_Index,
      --  Animation
      Prop_Transition);

   type CSS_Property_Set is array (CSS_Property) of Boolean;

   --  A CSS_Property_Set aggregate that names every literal but the last
   --  is still legal: its bounds simply stop early. Pinning the last
   --  literal is what makes a new property reach every such aggregate --
   --  Set_Properties, Layout_Affecting_Properties and
   --  Adi.Animation.Snaps_At_Midpoint.
   pragma Compile_Time_Error
     (CSS_Property'Last /= Prop_Transition,
      "a CSS_Property past Prop_Transition slips past the per-property "
      & "tables: name it in each of them, then move this check");

   --  Which properties a rule set names, whether it sets or clears them.
   function Set_Properties (S : Style_Rules) return CSS_Property_Set;

   --  Properties that inherit from Main_Part to sub-parts (matching CSS
   --  spec). Text/typography, cursor, visibility and SVG painting
   --  inherit; box-model and layout properties do not. Inherit_From reads
   --  this and nothing else, so a property changes side here alone.
   Inheritable_Properties : constant CSS_Property_Set :=
     [Prop_Color           | Prop_Font_Family    | Prop_Font_Size       |
      Prop_Font_Weight     | Prop_Font_Style     | Prop_Text_Align      |
      Prop_Vertical_Align  | Prop_Text_Decoration |
      Prop_Text_Overflow   | Prop_Text_Wrap_Mode | Prop_Overflow_Wrap   |
      Prop_Line_Height     |
      Prop_White_Space     | Prop_Cursor         | Prop_Visibility      |
      Prop_List_Style_Type | Prop_List_Style_Image |
      Prop_List_Style_Position | Prop_Direction |
      Prop_Fill            | Prop_Stroke         | Prop_Stroke_Width    |
      Prop_Fill_Opacity    | Prop_Stroke_Opacity | Prop_Fill_Rule       |
      Prop_Stroke_Linecap  | Prop_Stroke_Linejoin | Prop_Stroke_Dasharray |
      Prop_Stroke_Dashoffset | Prop_Stroke_Miterlimit |
      Prop_Border_Collapse | Prop_Border_Spacing | Prop_Caption_Side => True,
      others => False];

   --  Properties an element of a document (Adi.Widget.Html_View) takes
   --  from its parent where no rule names them: Inheritable_Properties
   --  but three, which parser_slots_test holds it to.
   --    text-decoration: CSS does not inherit it; a box's lines reach the
   --      text in it (Decorations).
   --    text-overflow: CSS does not inherit it (CSS Overflow 4); a
   --      widget's sub-parts take their main part's all the same.
   --    cursor: a document's elements carry none; the view shows the
   --      widget's.
   --  color takes its parent's as well where a rule names inherit or
   --  currentcolor; background-, outline- and border-color where a rule
   --  names inherit; opacity multiplies down the tree.
   --  Resolve_Element_Style reads this and those.
   Document_Inherited_Properties : constant CSS_Property_Set :=
     [Prop_Color           | Prop_Font_Family    | Prop_Font_Size       |
      Prop_Font_Weight     | Prop_Font_Style     | Prop_Text_Align      |
      Prop_Vertical_Align  |
      Prop_Text_Wrap_Mode  | Prop_Overflow_Wrap  | Prop_Line_Height    |
      Prop_White_Space     | Prop_Visibility      |
      Prop_List_Style_Type | Prop_List_Style_Image |
      Prop_List_Style_Position | Prop_Direction |
      Prop_Fill            | Prop_Stroke         | Prop_Stroke_Width    |
      Prop_Fill_Opacity    | Prop_Stroke_Opacity | Prop_Fill_Rule       |
      Prop_Stroke_Linecap  | Prop_Stroke_Linejoin | Prop_Stroke_Dasharray |
      Prop_Stroke_Dashoffset | Prop_Stroke_Miterlimit |
      Prop_Border_Collapse | Prop_Border_Spacing | Prop_Caption_Side => True,
      others => False];

   --  Inherit inheritable CSS properties from Parent into Child.
   --  For each property in Inheritable_Properties: if Child's field is
   --  Undefined, use Parent's field. The rest pass through unchanged.
   function Inherit_From (Parent, Child : Style_Rules) return Style_Rules;

   -------------------------------------------------
   --  Values a chain step names
   -------------------------------------------------

   --  Four bytes standing for one property's value. A value narrow
   --  enough sits in the reference itself and reaches no store; a wider
   --  one is an index into the store for its own type, so equal values
   --  in one store share one entry, and references from two stores (a
   --  document's and the application's) are compared by value, through
   --  their readers. Intern is overloaded per value type, so the argument
   --  picks the store.
   --
   --  A reference carries no record of which type made it: the property
   --  a chain step names is what says which reader to hand it to, which
   --  is what keeps Adi.Widget_Styles.Slot at eight bytes where a
   --  variant would stand as wide as the widest value.
   type Value_Ref is private;

   --  What a chain step carries where the step names no value: the
   --  spelling of clearing a property, which a setter cannot say by
   --  existing.
   No_Value_Ref : constant Value_Ref;

   --  A Decoration_Value as a handle into its store.
   type Decorations_Id is new Natural;
   No_Decorations : constant Decorations_Id := 0;

   --  The text decoration one box of a document sets, and through Above
   --  those of the boxes around it that reach its text (CSS Text
   --  Decoration 3, 2). Used_Color and Font_Size, of that box, are set as
   --  the document is laid out, where Thickness comes to pixels.
   type Decoration_Value is record
      Line       : Text_Decoration_Value := Default_Text_Decoration;
      Style      : Text_Decoration_Style_Value := Decoration_Solid;
      Color      : Color_Value := C (Current_Color);
      Thickness  : Decoration_Thickness_Value;
      Used_Color : Color_Value := C (Black);
      Font_Size  : Length_Value := Zero_Length;
      Above      : Decorations_Id := No_Decorations;
   end record;

   function Intern (V : Decoration_Value) return Decorations_Id;
   --  No_Decorations reads as no decoration.
   function Decoration_Of (Id : Decorations_Id) return Decoration_Value;

   function Intern (V : Color_Value)         return Value_Ref;
   function Intern (V : Length_Value)        return Value_Ref;
   function Intern (V : Size_Value)          return Value_Ref;
   function Intern (V : CSS_Box_Value)       return Value_Ref;
   function Intern (V : Border_Width_Value)  return Value_Ref;
   function Intern (V : Border_Color_Value)  return Value_Ref;
   function Intern (V : Border_Style_Value)  return Value_Ref;
   function Intern (V : Border_Radius_Value) return Value_Ref;
   function Intern (V : Gap_Value)           return Value_Ref;
   function Intern (V : Box_Shadow_Value)    return Value_Ref;
   function Intern (V : Transition_Spec)     return Value_Ref;
   function Intern (V : Opacity_Value)       return Value_Ref;
   function Intern (V : Flex_Grow_Value)     return Value_Ref;
   function Intern (V : Flex_Shrink_Value)   return Value_Ref;

   function Intern (V : Inset_Value)            return Value_Ref;
   function Intern (V : Line_Height_Value)      return Value_Ref;
   function Intern (V : Flex_Basis_Value)       return Value_Ref;
   function Intern (V : Object_Position_Value)  return Value_Ref;
   function Intern (V : Order_Value)            return Value_Ref;

   --  The four values that carry a CSS_Text_Id. A kind tag beside a
   --  Natural-ranged id does not fit the 31 bits a reference spends on
   --  a value, so these reach a store and the id rides in the stored
   --  value. A gradient background rides there too, as the Gradient_Id
   --  it holds: Linear_Gradient hands out one handle per distinct
   --  gradient, so equal gradients are one reference here as they are
   --  one value everywhere else.
   function Intern (V : Background_Image_Value)  return Value_Ref;
   function Intern (V : Font_Family_Value)       return Value_Ref;
   function Intern (V : List_Style_Type_Value)   return Value_Ref;
   function Intern (V : List_Style_Image_Value)  return Value_Ref;

   function Intern (V : Display_Value)         return Value_Ref;
   function Intern (V : Overflow_Value)        return Value_Ref;
   function Intern (V : Cursor_Value)          return Value_Ref;
   function Intern (V : Text_Align_Value)      return Value_Ref;
   function Intern (V : Text_Wrap_Mode_Value)  return Value_Ref;
   function Intern (V : Font_Weight_Value)     return Value_Ref;
   function Intern (V : Flex_Direction_Value)  return Value_Ref;
   function Intern (V : Justify_Content_Value) return Value_Ref;
   function Intern (V : Align_Items_Value)     return Value_Ref;

   function Intern (V : Position_Value)            return Value_Ref;
   function Intern (V : Visibility_Value)          return Value_Ref;
   function Intern (V : Float_Kind)               return Value_Ref;
   function Intern (V : Clear_Kind)               return Value_Ref;
   function Intern (V : Content_Value)            return Value_Ref;
   function Intern (V : Mask_Size_Value)          return Value_Ref;
   function Intern (V : Outline_Style_Kind)        return Value_Ref;
   function Intern (V : Font_Style_Value)          return Value_Ref;
   function Intern (V : Vertical_Align_Value)      return Value_Ref;
   function Intern (V : Text_Decoration_Value)     return Value_Ref;
   function Intern (V : Text_Decoration_Style_Value) return Value_Ref;
   function Intern (V : Decoration_Thickness_Value) return Value_Ref;
   function Intern (V : List_Style_Position_Value) return Value_Ref;
   function Intern (V : White_Space_Value)         return Value_Ref;
   function Intern (V : Direction_Value)           return Value_Ref;
   function Intern (V : Unicode_Bidi_Value)        return Value_Ref;
   function Intern (V : Text_Overflow_Value)       return Value_Ref;
   function Intern (V : Object_Fit_Value)          return Value_Ref;
   function Intern (V : Flex_Wrap_Value)           return Value_Ref;
   function Intern (V : Align_Self_Value)          return Value_Ref;
   function Intern (V : Align_Content_Value)       return Value_Ref;
   function Intern (V : Justify_Value)             return Value_Ref;

   function Intern (V : Grid_Columns_Value)     return Value_Ref;
   function Intern (V : Grid_Rows_Value)        return Value_Ref;
   function Intern (V : Grid_Column_Value)      return Value_Ref;
   function Intern (V : Grid_Row_Value)         return Value_Ref;
   function Intern (V : Grid_Column_Span_Value) return Value_Ref;
   function Intern (V : Grid_Row_Span_Value)    return Value_Ref;
   function Intern (V : Grid_Tracks_Id)         return Value_Ref;
   function Intern (V : Grid_Auto_Flow_Value)   return Value_Ref;
   function Intern (V : Grid_Areas_Value)       return Value_Ref;
   function Intern (V : Grid_Area_Value)        return Value_Ref;

   function Intern (V : Paint_Id)               return Value_Ref;
   function Intern (V : Dash_Array_Id)          return Value_Ref;
   function Intern (V : Background_Layers_Id)   return Value_Ref;
   function Intern (V : Fill_Rule_Value)        return Value_Ref;
   function Intern (V : Stroke_Linecap_Value)   return Value_Ref;
   function Intern (V : Stroke_Linejoin_Value)  return Value_Ref;
   function Intern (V : Miter_Limit_Value)      return Value_Ref;
   function Intern (V : Border_Collapse_Value)  return Value_Ref;
   function Intern (V : Caption_Side_Value)     return Value_Ref;
   function Intern (V : Overflow_Wrap_Value)    return Value_Ref;
   function Intern (V : Box_Sizing_Value)       return Value_Ref;
   function Intern (V : Z_Index_Value)          return Value_Ref;

   --  The value a reference names. Reading one as the wrong type
   --  answers a value rather than an error, so a caller pairs every
   --  reference with the property that made it.
   function Color_Of         (R : Value_Ref) return Color_Value;
   function Length_Of        (R : Value_Ref) return Length_Value;
   function Size_Of          (R : Value_Ref) return Size_Value;
   function Box_Of           (R : Value_Ref) return CSS_Box_Value;
   function Border_Width_Of  (R : Value_Ref) return Border_Width_Value;
   function Border_Color_Of  (R : Value_Ref) return Border_Color_Value;
   function Border_Style_Of  (R : Value_Ref) return Border_Style_Value;
   function Border_Radius_Of (R : Value_Ref) return Border_Radius_Value;
   function Gap_Of           (R : Value_Ref) return Gap_Value;
   function Box_Shadow_Of    (R : Value_Ref) return Box_Shadow_Value;
   function Transition_Of    (R : Value_Ref) return Transition_Spec;
   function Opacity_Of       (R : Value_Ref) return Opacity_Value;
   function Flex_Grow_Of     (R : Value_Ref) return Flex_Grow_Value;
   function Flex_Shrink_Of   (R : Value_Ref) return Flex_Shrink_Value;

   function Inset_Of           (R : Value_Ref) return Inset_Value;
   function Line_Height_Of     (R : Value_Ref) return Line_Height_Value;
   function Flex_Basis_Of      (R : Value_Ref) return Flex_Basis_Value;
   function Object_Position_Of (R : Value_Ref) return Object_Position_Value;
   function Order_Of           (R : Value_Ref) return Order_Value;

   function Background_Image_Of (R : Value_Ref) return Background_Image_Value;
   function Font_Family_Of      (R : Value_Ref) return Font_Family_Value;
   function List_Style_Type_Of  (R : Value_Ref) return List_Style_Type_Value;
   function List_Style_Image_Of (R : Value_Ref) return List_Style_Image_Value;

   function Display_Of         (R : Value_Ref) return Display_Value;
   function Overflow_Of        (R : Value_Ref) return Overflow_Value;
   function Cursor_Of          (R : Value_Ref) return Cursor_Value;
   function Text_Align_Of      (R : Value_Ref) return Text_Align_Value;
   function Text_Wrap_Mode_Of  (R : Value_Ref) return Text_Wrap_Mode_Value;
   function Font_Weight_Of     (R : Value_Ref) return Font_Weight_Value;
   function Flex_Direction_Of  (R : Value_Ref) return Flex_Direction_Value;
   function Justify_Content_Of (R : Value_Ref) return Justify_Content_Value;
   function Align_Items_Of     (R : Value_Ref) return Align_Items_Value;

   function Position_Of            (R : Value_Ref) return Position_Value;
   function Visibility_Of          (R : Value_Ref) return Visibility_Value;
   function Float_Kind_Of          (R : Value_Ref) return Float_Kind;
   function Clear_Of               (R : Value_Ref) return Clear_Kind;
   function Content_Of             (R : Value_Ref) return Content_Value;
   function Mask_Size_Of           (R : Value_Ref) return Mask_Size_Value;
   function Outline_Style_Of       (R : Value_Ref) return Outline_Style_Kind;
   function Font_Style_Of          (R : Value_Ref) return Font_Style_Value;
   function Vertical_Align_Of      (R : Value_Ref) return Vertical_Align_Value;
   function Text_Decoration_Of     (R : Value_Ref)
     return Text_Decoration_Value;
   function List_Style_Position_Of (R : Value_Ref)
     return List_Style_Position_Value;
   function White_Space_Of         (R : Value_Ref) return White_Space_Value;
   function Direction_Of           (R : Value_Ref) return Direction_Value;
   function Unicode_Bidi_Of        (R : Value_Ref) return Unicode_Bidi_Value;
   function Text_Overflow_Of       (R : Value_Ref) return Text_Overflow_Value;
   function Object_Fit_Of          (R : Value_Ref) return Object_Fit_Value;
   function Flex_Wrap_Of           (R : Value_Ref) return Flex_Wrap_Value;
   function Align_Self_Of          (R : Value_Ref) return Align_Self_Value;
   function Align_Content_Of       (R : Value_Ref) return Align_Content_Value;
   function Justify_Of             (R : Value_Ref) return Justify_Value;

   function Grid_Columns_Of     (R : Value_Ref) return Grid_Columns_Value;
   function Grid_Rows_Of        (R : Value_Ref) return Grid_Rows_Value;
   function Grid_Column_Of      (R : Value_Ref) return Grid_Column_Value;
   function Grid_Row_Of         (R : Value_Ref) return Grid_Row_Value;
   function Grid_Column_Span_Of (R : Value_Ref) return Grid_Column_Span_Value;
   function Grid_Row_Span_Of    (R : Value_Ref) return Grid_Row_Span_Value;
   function Tracks_Id_Of        (R : Value_Ref) return Grid_Tracks_Id;
   function Grid_Auto_Flow_Of   (R : Value_Ref) return Grid_Auto_Flow_Value;
   function Grid_Areas_Of       (R : Value_Ref) return Grid_Areas_Value;
   function Grid_Area_Of        (R : Value_Ref) return Grid_Area_Value;

   function Paint_Id_Of        (R : Value_Ref) return Paint_Id;
   function Dash_Array_Of      (R : Value_Ref) return Dash_Array_Id;
   function Background_Layers_Of (R : Value_Ref) return Background_Layers_Id;
   function Fill_Rule_Of       (R : Value_Ref) return Fill_Rule_Value;
   function Stroke_Linecap_Of  (R : Value_Ref) return Stroke_Linecap_Value;
   function Stroke_Linejoin_Of (R : Value_Ref) return Stroke_Linejoin_Value;
   function Miter_Limit_Of     (R : Value_Ref) return Miter_Limit_Value;
   function Border_Collapse_Of (R : Value_Ref) return Border_Collapse_Value;
   function Caption_Side_Of    (R : Value_Ref) return Caption_Side_Value;
   function Overflow_Wrap_Of   (R : Value_Ref) return Overflow_Wrap_Value;
   function Box_Sizing_Of      (R : Value_Ref) return Box_Sizing_Value;
   function Z_Index_Of         (R : Value_Ref) return Z_Index_Value;

   --  What a reference carries where the property's value cascades one
   --  part at a time: one margin side, one border-style edge, one
   --  placement longhand's line.
   function Intern (V : Margin_Value)      return Value_Ref;
   function Intern (V : Border_Style_Kind) return Value_Ref;
   function Intern (V : Grid_Line_Value)   return Value_Ref;

   function Margin_Of     (R : Value_Ref) return Margin_Value;
   function Edge_Style_Of (R : Value_Ref) return Border_Style_Kind;
   function Grid_Line_Of  (R : Value_Ref) return Grid_Line_Value;

   --  Whether the reference reached a store rather than holding its
   --  value outright. Instrumentation a test reads.
   function Is_Stored (R : Value_Ref) return Boolean;

   --  The properties Apply_Property and Clear_Property carry, and so
   --  the ones Adi.Widget_Styles' composer offers a setter for: every
   --  CSS_Property but Prop_Transform and Prop_Overflow_Wrap, which a
   --  document's slots alone hold and a Style_Rules has no field for.
   --  Composing does not ask for a field of one's own -- Prop_Overflow owns none and names both
   --  axes through Set_Overflow_Shorthand above, which is the same
   --  expansion Adi.CSS_Parser gives the declaration.
   --
   --  The chain asks nothing of this at run time: it carries a setter
   --  per property, and the two case statements above have no `others`.
   --  It stands as the answer a caller deciding whether to emit a chain
   --  step reads, and as what the composer's tests hold the set to.
   Composable_Properties : constant CSS_Property_Set :=
     [Prop_Transform | Prop_Overflow_Wrap => False, others => True];

   --  Which of a property's values a slot carries. First_Part is the
   --  one most properties use; an edge or corner uses the position of
   --  its Edge or Corner literal, a gap axis its own, a grid template's
   --  track list the second of grid-template-columns' and -rows', a
   --  placement longhand the position of its Grid_Line_Edge literal in
   --  grid-area,
   --  background-position, -size and -repeat those after the first of
   --  background-image's, `translate` the one after `transform`, and
   --  text-decoration-color, -style and -thickness those after the first
   --  of text-decoration's.
   type Slot_Part is range 0 .. 3;

   First_Part      : constant Slot_Part := 0;
   Gap_Row_Part    : constant Slot_Part := 0;
   Gap_Column_Part : constant Slot_Part := 1;
   Tracks_Part     : constant Slot_Part := 1;
   Translate_Part  : constant Slot_Part := 1;
   --  text-decoration's longhands after text-decoration-line.
   Decoration_Color_Part     : constant Slot_Part := 1;
   Decoration_Style_Part     : constant Slot_Part := 2;
   Decoration_Thickness_Part : constant Slot_Part := 3;

   function Line_Part (E : Grid_Line_Edge) return Slot_Part is
     (Slot_Part (Grid_Line_Edge'Pos (E)));
   function Geometry_Part (L : Background_Longhand) return Slot_Part is
     (Slot_Part (Background_Longhand'Pos (L)));

   --  Properties whose values cascade one part at a time, and so the
   --  ones the four-argument Apply_Property and Clear_Property below
   --  answer for. Every other property carries its whole value in one
   --  part, which the three-argument forms take.
   Parted_Properties : constant CSS_Property_Set :=
     [Prop_Padding | Prop_Margin | Prop_Border_Width | Prop_Border_Color
      | Prop_Border_Style | Prop_Border_Radius | Prop_Gap
      | Prop_Grid_Columns | Prop_Grid_Rows | Prop_Grid_Area
      | Prop_Transform => True,
      others => False];

   --  Sets P in S to the value R names, reading R as the type P holds.
   --  The case has no `others`, so every property is answered for.
   --  The three-argument form names the property's whole value, so
   --  `padding` takes a CSS_Box_Value and reaches all four edges.
   procedure Apply_Property
     (S : in out Style_Rules; P : CSS_Property; R : Value_Ref)
     with Pre => Composable_Properties (P);

   --  One part of a property whose values cascade separately: the edge
   --  or corner at Part's position, a gap axis, or the track list. The
   --  parts P does not name are left to the cascade, which is what a
   --  side longhand asks for. A property outside Parted_Properties
   --  reads Part as First_Part and takes its whole value.
   procedure Apply_Property
     (S : in out Style_Rules; P : CSS_Property; Part : Slot_Part;
      R : Value_Ref)
     with Pre => Composable_Properties (P);

   --  Takes P in S to cleared: named, and holding no value, which is
   --  what stops an earlier rule in the cascade showing through.
   procedure Clear_Property (S : in out Style_Rules; P : CSS_Property);

   --  Clears one part, on the terms Apply_Property states above.
   procedure Clear_Property
     (S : in out Style_Rules; P : CSS_Property; Part : Slot_Part);

   --  Distinct values the per-type stores hold, and the storage
   --  elements their entries occupy. A value narrow enough to sit in a
   --  reference reaches no store and counts in neither. The paint store
   --  is not in them: Interned_Paints reports it.
   function Interned_Values return Natural;
   function Interned_Value_Bytes return Natural;

   --  Instrumentation: the per-type value stores one at a time, for
   --  MCP's perf_stats and for tests. It follows how the stores are
   --  laid out and changes with them; Interned_Values and
   --  Interned_Value_Bytes are the figures that stay.
   package Store_Statistics is

      type Value_Store_Name is
        (Color_Store, Length_Store, Size_Store, Box_Store,
         Border_Width_Store, Border_Color_Store, Border_Style_Store,
         Border_Radius_Store, Gap_Store, Shadow_Store, Transition_Store,
         Float_Store, Inset_Store, Line_Height_Store, Flex_Basis_Store,
         Object_Position_Store, Background_Image_Store, Font_Family_Store,
         List_Style_Type_Store, List_Style_Image_Store, Content_Store,
         Mask_Size_Store, Order_Store, Z_Index_Store, Margin_Store,
         Grid_Track_Store, Grid_Line_Store, Grid_Line_Set_Store,
         Background_Layer_Store, Decoration_Store, Paint_Store);

      --  Entries the store holds, and the storage elements they occupy.
      function Entries (Store : Value_Store_Name) return Natural;
      function Entry_Bytes (Store : Value_Store_Name) return Natural;

      --  The storage the store's containers hold: the value vector's
      --  capacity and the digest index's buckets, nodes and index
      --  vectors, each index vector at its length. Allocator headers are
      --  not in it.
      function Held_Bytes (Store : Value_Store_Name) return Natural;

      --  The store's key in perf_stats' style_stores, which the intern
      --  trace names it by too: "paints" for the paint store, the type
      --  for the rest ("color", "grid_line_set"), which sit under values.
      function Store_Key (Store : Value_Store_Name) return String;

   end Store_Statistics;

   -------------------------------------------------
   --  A rule set as a slot list
   -------------------------------------------------

   --  A rule set as it is stored and worked on: the properties it names
   --  and nothing else, one eight-byte slot each, in property order. A
   --  rule naming three properties is 24 bytes where the record naming
   --  all ninety-five is 1,176.
   --
   --  Merging, inheriting and interning are comparisons of keys, so
   --  none of them names a property: each walks two ordered lists at
   --  the three properties a rule carries rather than ninety-five fields.
   --  Slots_Of and Rules_Of below convert, which is what leaves the
   --  aggregate as the form an author writes; Adi.CSS_Parser fills slots.
   type Rule_Slots is private;

   --  A list naming nothing, which is what a Rule_Slots starts as.
   Empty_Rule_Slots : constant Rule_Slots;

   --  A property whose values cascade one at a time -- a border or
   --  padding edge, a border-radius corner, a gap axis, the track
   --  lists travelling with grid-template-columns and -rows, a placement longhand of grid-area, the position, size and
   --  repeat of background-image, transform beside translate, the
   --  longhands of text-decoration -- carries a slot per
   --  value, so border-top-width from one rule and border-left-width
   --  from another both stand. Every other property carries one, and
   --  the shorthand `overflow` carries none: it is stored as its two
   --  axes. So a rule set naming the whole vocabulary at once is
   --  eighty-five single slots and forty-four group slots, and
   --  nothing composes past that -- merging and inheriting each answer
   --  with the union of two such lists.
   --
   --  The sum does not fold at compile time, so what holds the figure
   --  is style_property_table_test, which measures it through Slots_Of
   --  on a rule set naming every property. A part added without raising
   --  this fails there rather than indexing past the list.
   Max_Rule_Slots : constant := 129;

   function Slots_Of (S : Style_Rules)  return Rule_Slots;
   function Slots_Of (H : Rules_Handle) return Rule_Slots;
   function Rules_Of (L : Rule_Slots)   return Style_Rules;
   function Intern_Rules (L : Rule_Slots) return Rules_Handle;

   --  Slots the list holds, and the key each one carries.
   --  Instrumentation a test reads: the value under a key is read
   --  through Rules_Of, which is what says how it is typed.
   function Slot_Count (L : Rule_Slots) return Natural;
   function Slot_Property (L : Rule_Slots; I : Positive) return CSS_Property;
   function Slot_Part_Of (L : Rule_Slots; I : Positive) return Slot_Part;

   --  Filling a list one value at a time, which is how Adi.CSS_Parser
   --  builds a rule set out of the declarations it reads. A key the
   --  list already holds is replaced, so a rule naming a property twice
   --  keeps the last as the cascade says, and the list holds one slot
   --  per key however many declarations reach it -- Max_Rule_Slots is
   --  what the keys number, so it bounds any sequence of these.
   --
   --  Where a value lands is what Slots_Of says. The three-argument
   --  form takes every key P owns, so `padding` reaches its four edges
   --  and a longhand ahead of it stands aside; the four-argument form
   --  takes the one part it names and leaves P's other parts to the
   --  cascade. No_Grid_Tracks names a template's second part as holding
   --  nothing, so a rule naming `none` takes the tracks off a rule ahead
   --  of it.
   --
   --  `overflow` reaches two keys by naming two properties rather than
   --  two parts of one: Prop_Overflow owns no slot, and the rule set
   --  holds Prop_Overflow_X and Prop_Overflow_Y, each at First_Part.
   procedure Apply_Property
     (L : in out Rule_Slots; P : CSS_Property; R : Value_Ref);
   procedure Apply_Property
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part;
      R : Value_Ref);

   --  A key named as holding no value, which is what CSS `initial`
   --  comes to. The three-argument form reaches every key P owns, so
   --  `padding: initial` clears its four edges and `overflow: initial`
   --  clears both axes; the four-argument form clears the one part it
   --  names and leaves P's others to the cascade, which is what
   --  `padding-top: initial` asks for. A property outside
   --  Parted_Properties reads Part as its whole value.
   --
   --  A gap axis is named as holding its initial value rather than as
   --  holding none: the two are the same value, and only the first is a
   --  rule set the record can hold, so both forms answer with it and
   --  clearing the property is clearing its two axes. Slots_Of says
   --  why.
   procedure Clear_Property (L : in out Rule_Slots; P : CSS_Property);
   procedure Clear_Property
     (L : in out Rule_Slots; P : CSS_Property; Part : Slot_Part);

   --  Override wins every key it names and the rest of Base stands, so
   --  a rule naming one border edge leaves the other three alone.
   function Merge (Base, Override : Rule_Slots) return Rule_Slots;
   function Merge (Base : Rule_Slots; Override : Rules_Handle)
     return Rule_Slots;
   function Merge (Base, Override : Rules_Handle) return Rules_Handle;

   --  Merge (L, Override) taken in place, with no second list beside L:
   --  how a cascade folds rule after rule into the one it builds.
   procedure Merge_Into (L : in out Rule_Slots; Override : Rule_Slots);
   procedure Merge_Into (L : in out Rule_Slots; Override : Rules_Handle);

   function Set_Properties (L : Rule_Slots) return CSS_Property_Set;

   --  Whether L names P holding a value, at any part, rather than
   --  cleared or not at all: Is_Set on the field Rules_Of would fill.
   function Sets (L : Rule_Slots; P : CSS_Property) return Boolean;

   --  What L holds under one key: nothing, the key cleared, or a value,
   --  which Value_Of answers (No_Value_Ref for the other two) and the
   --  reader for P's type reads.
   type Slot_State is (Absent, Cleared, Valued);

   function State_Of
     (L : Rule_Slots; P : CSS_Property; Part : Slot_Part := First_Part)
      return Slot_State;
   function Value_Of
     (L : Rule_Slots; P : CSS_Property; Part : Slot_Part := First_Part)
      return Value_Ref;

   --  Every key of P out of L, which is then silent on P.
   procedure Remove_Property (L : in out Rule_Slots; P : CSS_Property);

   --  The set of placement lines and the background geometry L names
   --  interned, as Resolve interns them: a cascade keeping its slots
   --  fixes their place in the store when it is computed, not when it is
   --  first read.
   procedure Intern_Lines (L : Rule_Slots);

   --  Each key Parent names that Child does not, where the property is
   --  in Inheritable_Properties, is taken from Parent. That table is
   --  the whole statement of the policy. A Child color of currentcolor
   --  is `inherit` (CSS Color 4 §6.4), and takes Parent's where Parent
   --  names one.
   function Inherit_From (Parent, Child : Rule_Slots) return Rule_Slots;

   --  L := Inherit_From (Parent, L), in place. A Child font-weight of
   --  bolder or lighter steps from Parent's.
   procedure Inherit_Into (L : in out Rule_Slots; Parent : Rule_Slots);

   --  The properties a rule set carries and the values under them.
   --  Which side of a group a value sits on is left to the comparison
   --  the store makes: a group holds four values at most, so two rule
   --  sets that differ only in which edge they name share a bucket and
   --  are separated there.
   function Hash (L : Rule_Slots) return Ada.Containers.Hash_Type;

   -------------------------------------------------
   -- Resolved style for rendering
   -------------------------------------------------

   --  The colour fields of a resolved style that can hold currentcolor's
   --  used value rather than a colour of their own.
   type Current_Color_Field is
     (CC_Background, CC_Border_Top, CC_Border_Right, CC_Border_Bottom,
      CC_Border_Left, CC_Outline, CC_Shadow);

   type Current_Color_Fields is array (Current_Color_Field) of Boolean
     with Pack;

   No_Current_Color_Fields : constant Current_Color_Fields :=
     [others => False];

   function Border_Field (E : Edge) return Current_Color_Field is
     (Current_Color_Field'Val
        (Current_Color_Field'Pos (CC_Border_Top) + Edge'Pos (E)));

   type Resolved_Style is record
      -- Colors
      Color            : Color_Value := Default_Color;
      Background_Color : Color_Value := Default_Background;
      Background_Image : Background_Image_Value := Default_Background_Image;

      -- Border
      Border_Radius    : Border_Radius_Value := Default_Radius;
      Border_Width     : Border_Width_Value := Default_Border_Width;
      Border_Color     : Border_Color_Value := Default_Border_Color_Val;
      Border_Style     : Border_Style_Value := Default_Border_Style;

      -- Outline
      --  This and Current_Colored, in what would be alignment padding
      --  before the next field.
      Outline_Style    : Outline_Style_Kind := Default_Outline_Style;

      --  The fields Use_Current_Color took from currentcolor. It answers
      --  for a field only while nothing has assigned the field, or the
      --  color, since: whoever does clears the entry.
      Current_Colored  : Current_Color_Fields := No_Current_Color_Fields;

      Outline_Width    : Length_Value := Default_Outline_Width;
      Outline_Color    : Color_Value := Default_Outline_Color;
      Outline_Offset   : Length_Value := Default_Outline_Offset;

      -- Spacing
      Padding          : CSS_Box_Value := Default_CSS_Box;
      Margin           : Margin_Sides  := Zero_Margin_Sides;

      -- Sizing
      Width            : Size_Value := Default_Size;
      Height           : Size_Value := Default_Size;
      Min_Width        : Size_Value := Default_Size;
      Max_Width        : Size_Value := Default_Size;
      Min_Height       : Size_Value := Default_Size;
      Max_Height       : Size_Value := Default_Size;

      -- Typography
      Font_Family      : Font_Handle := Default_Font;
      Font_Size        : Length_Value := Default_Font_Size;
      Font_Weight      : Absolute_Font_Weight := Default_Font_Weight;
      Font_Style       : Font_Style_Value := Default_Font_Style;
      Text_Align       : Text_Align_Value := Default_Text_Align;
      Vertical_Align   : Vertical_Align_Value := Default_Vertical_Align;
      Text_Decoration  : Text_Decoration_Value := Default_Text_Decoration;
      --  Here, in what would be alignment padding before List_Style_Image.
      Caption_Side     : Caption_Side_Value := Default_Caption_Side;
      Overflow_Wrap    : Overflow_Wrap_Value := Default_Overflow_Wrap;
      List_Style_Type  : List_Style_Type_Value := Default_List_Style_Type;
      List_Style_Image : List_Style_Image_Value := No_List_Image;
      List_Style_Position : List_Style_Position_Value := Default_List_Style_Position;
      White_Space      : White_Space_Value := Default_White_Space;
      Direction        : Direction_Value := Default_Direction;
      Unicode_Bidi     : Unicode_Bidi_Value := Default_Unicode_Bidi;
      Text_Overflow    : Text_Overflow_Value := Default_Text_Overflow;
      Text_Wrap_Mode   : Text_Wrap_Mode_Value := Default_Text_Wrap_Mode;
      --  These two, in what would be alignment padding.
      Cursor           : Cursor_Value := Default_Cursor;
      Object_Fit       : Object_Fit_Value := Default_Object_Fit;
      Line_Height      : Line_Height_Value := Default_Line_Height;

      -- Layout (stored per-axis; `overflow` shorthand expands to both)
      Display          : Display_Value := Default_Display;
      Position         : Position_Value := Default_Position;
      --  These two and Border_Collapse below sit in what would be
      --  alignment padding before the next field.
      Box_Sizing       : Box_Sizing_Value := Default_Box_Sizing;
      Clear_Mode       : Clear_Kind := Default_Clear;
      Top              : Inset_Value := Default_Inset;
      Right            : Inset_Value := Default_Inset;
      Bottom           : Inset_Value := Default_Inset;
      Left             : Inset_Value := Default_Inset;
      Overflow_X       : Overflow_Value := Default_Overflow;
      Overflow_Y       : Overflow_Value := Default_Overflow;
      Visibility       : Visibility_Value := Default_Visibility;
      Float_Mode       : Float_Kind := Default_Float;
      Content          : Content_Value := Default_Content;
      --  Here, in what would be alignment padding before the next field.
      Border_Spacing   : Dash_Array_Id := Default_Border_Spacing;
      --  Background_Image's position, size and repeat; here, in what
      --  would be alignment padding before the next field.
      Background_Geometry : Background_Geometry_Id := No_Background_Geometry;
      --  Of a document's element, its text-decoration and those around
      --  it, which its text is drawn with in place of Text_Decoration,
      --  the element's own line.
      Decorations      : Decorations_Id := No_Decorations;
      Mask_Image       : Background_Image_Value := Default_Background_Image;
      Mask_Size        : Mask_Size_Value := Default_Mask_Size;
      Mask_Position    : Object_Position_Value := Default_Mask_Position;

      -- Visual
      Opacity          : Opacity_Value := Default_Opacity;
      --  The moves of transform and of translate, which add up: an
      --  interned CSS_Box_Value, transform's x and y its Top and Right,
      --  translate's its Bottom and Left. No_Value_Ref when both are
      --  none, which a move by zero is not.
      Translation      : Value_Ref := No_Value_Ref;
      Box_Shadow       : Box_Shadow_Value := Default_Box_Shadow;

      -- Object/Image
      Object_Position  : Object_Position_Value := Default_Object_Position;

      -- Flexbox Container
      Flex_Direction   : Flex_Direction_Value := Default_Flex_Direction;
      Flex_Wrap        : Flex_Wrap_Value := Default_Flex_Wrap;
      Justify_Content  : Justify_Content_Value := Default_Justify_Content;
      Align_Items      : Align_Items_Value := Default_Align_Items;
      Align_Content    : Align_Content_Value := Default_Align_Content;
      Justify_Items    : Justify_Value := Default_Justify_Items;
      Grid_Auto_Flow   : Grid_Auto_Flow_Value := Default_Grid_Auto_Flow;
      Gap              : Gap_Value := Default_Gap;
      Grid_Columns       : Grid_Columns_Value  := Default_Grid_Columns;
      Grid_Rows          : Grid_Rows_Value    := Default_Grid_Rows;
      --  The track lists; Grid_Column_Tracks and Grid_Row_Tracks read
      --  the first two, Tracks_Of any.
      Column_Tracks      : Grid_Tracks_Id     := No_Grid_Tracks;
      Row_Tracks         : Grid_Tracks_Id     := No_Grid_Tracks;
      Auto_Columns       : Grid_Tracks_Id     := No_Grid_Tracks;
      Auto_Rows          : Grid_Tracks_Id     := No_Grid_Tracks;
      Grid_Template_Areas : Grid_Areas_Value  := No_Grid_Areas;

      -- Flexbox Item
      Align_Self       : Align_Self_Value := Default_Align_Self;
      Justify_Self     : Justify_Value := Default_Justify_Self;
      Flex_Grow        : Flex_Grow_Value := Default_Flex_Grow;
      Flex_Shrink      : Flex_Shrink_Value := Default_Flex_Shrink;
      Flex_Basis       : Flex_Basis_Value := Default_Flex_Basis;
      Order            : Order_Value := Default_Order;
      Grid_Column      : Grid_Column_Value := Default_Grid_Column;
      Grid_Row         : Grid_Row_Value := Default_Grid_Row;
      Grid_Column_Span : Grid_Column_Span_Value := Default_Grid_Column_Span;
      Grid_Row_Span    : Grid_Row_Span_Value := Default_Grid_Row_Span;
      Grid_Lines       : Grid_Lines_Id := No_Grid_Lines;

      -- SVG painting, as computed: context-fill and context-stroke stay
      -- the keywords (Used_Paint).
      Fill              : Paint_Id := Default_Fill;
      Stroke            : Paint_Id := Default_Stroke;
      Stroke_Width      : Length_Value := Default_Stroke_Width;
      Fill_Opacity      : Opacity_Value := Default_Paint_Opacity;
      Stroke_Opacity    : Opacity_Value := Default_Paint_Opacity;
      Fill_Rule         : Fill_Rule_Value := Default_Fill_Rule;
      Stroke_Linecap    : Stroke_Linecap_Value := Default_Stroke_Linecap;
      Stroke_Linejoin   : Stroke_Linejoin_Value := Default_Stroke_Linejoin;
      Border_Collapse   : Border_Collapse_Value := Default_Border_Collapse;
      Stroke_Dasharray  : Dash_Array_Id := Default_Stroke_Dasharray;
      Stroke_Dashoffset : Length_Value := Default_Stroke_Dashoffset;
      Stroke_Miterlimit : Miter_Limit_Value := Default_Stroke_Miterlimit;

      -- Stacking
      Z_Index           : Z_Index_Value := Default_Z_Index;

      -- Animation
      Transition       : Transition_Spec := Default_Transition;

   end record;

   function Grid_Column_Tracks (S : Resolved_Style) return Grid_Track_List is
     (Tracks_Of (S.Column_Tracks));
   function Grid_Row_Tracks (S : Resolved_Style) return Grid_Track_List is
     (Tracks_Of (S.Row_Tracks));

   function Resolve (S : Style_Rules) return Resolved_Style;
   function Resolve (L : Rule_Slots) return Resolved_Style;

   --  The colour currentcolor names in Style: its color, or black, the
   --  initial color (CSS's CanvasText), where it has none.
   function Used_Current_Color (Style : Resolved_Style) return Color_Value;

   --  currentcolor taken to its used value (CSS Color 4 §6.4): in
   --  background-color, each border colour, outline-color, the
   --  box-shadow colour and the stops of a background-image gradient, to
   --  Used_Current_Color; in color, which inherits it, to the initial
   --  color. Current_Colored names the fields that held the keyword, so
   --  a transition on color carries them; an entry already set stays.
   --  fill and stroke keep it.
   procedure Use_Current_Color (Style : in out Resolved_Style);

   --  The fields one property owns, copied from Source into Target.
   procedure Copy_Property
     (P      : CSS_Property;
      Source : Resolved_Style;
      Target : in out Resolved_Style);

   --  Whether two resolved styles disagree on the fields one property
   --  owns.
   function Property_Differs
     (P : CSS_Property; L, R : Resolved_Style) return Boolean;

   --  Properties whose resolved value reaches layout, so a change to one
   --  demands a new layout pass rather than a repaint. The rest reach the
   --  frame another way: border-style through the raw border width,
   --  visibility through the fold of collapse onto hidden, the two text
   --  alignments through Build_Items, object-fit through the draw path.
   Layout_Affecting_Properties : constant CSS_Property_Set :=
     [Prop_Color               => False,
      Prop_Background_Color    => False,
      Prop_Background_Image    => False,
      Prop_Border_Radius       => False,
      Prop_Border_Width        => True,
      Prop_Border_Color        => False,
      Prop_Border_Style        => False,
      Prop_Outline_Width       => False,
      Prop_Outline_Color       => False,
      Prop_Outline_Style       => False,
      Prop_Outline_Offset      => False,
      Prop_Padding             => True,
      Prop_Margin              => True,
      Prop_Width               => True,
      Prop_Height              => True,
      Prop_Min_Width           => True,
      Prop_Max_Width           => True,
      Prop_Min_Height          => True,
      Prop_Max_Height          => True,
      Prop_Box_Sizing          => True,
      Prop_Font_Family         => True,
      Prop_Font_Size           => True,
      Prop_Font_Weight         => True,
      Prop_Font_Style          => True,
      Prop_Text_Align          => False,
      Prop_Vertical_Align      => False,
      Prop_Text_Decoration     => True,
      Prop_List_Style_Type     => True,
      Prop_List_Style_Image    => True,
      Prop_List_Style_Position => True,
      Prop_White_Space         => True,
      Prop_Text_Overflow       => True,
      Prop_Text_Wrap_Mode      => True,
      Prop_Overflow_Wrap       => True,
      Prop_Line_Height         => True,
      Prop_Direction           => True,
      Prop_Unicode_Bidi        => True,
      Prop_Display             => True,
      Prop_Position            => True,
      Prop_Overflow            => False,
      Prop_Overflow_X          => True,
      Prop_Overflow_Y          => True,
      Prop_Visibility          => False,
      Prop_Float               => True,
      Prop_Clear               => True,
      Prop_Content             => True,
      Prop_Mask_Image          => False,
      Prop_Mask_Size           => False,
      Prop_Mask_Position       => False,
      Prop_Top                 => True,
      Prop_Right               => True,
      Prop_Bottom              => True,
      Prop_Left                => True,
      Prop_Opacity             => False,
      Prop_Transform           => True,
      Prop_Cursor              => False,
      Prop_Box_Shadow          => False,
      Prop_Object_Fit          => False,
      Prop_Object_Position     => False,
      Prop_Flex_Direction      => True,
      Prop_Flex_Wrap           => True,
      Prop_Justify_Content     => True,
      Prop_Align_Items         => True,
      Prop_Align_Content       => True,
      Prop_Justify_Items       => True,
      Prop_Gap                 => True,
      Prop_Grid_Columns        => True,
      Prop_Grid_Rows           => True,
      Prop_Grid_Template_Areas => True,
      Prop_Grid_Auto_Columns   => True,
      Prop_Grid_Auto_Rows      => True,
      Prop_Grid_Auto_Flow      => True,
      Prop_Align_Self          => True,
      Prop_Justify_Self        => True,
      Prop_Flex_Grow           => True,
      Prop_Flex_Shrink         => True,
      Prop_Flex_Basis          => True,
      Prop_Order               => True,
      Prop_Grid_Column         => True,
      Prop_Grid_Row            => True,
      Prop_Grid_Column_Span    => True,
      Prop_Grid_Row_Span       => True,
      Prop_Grid_Area           => True,
      Prop_Fill                => False,
      Prop_Stroke              => False,
      Prop_Stroke_Width        => False,
      Prop_Fill_Opacity        => False,
      Prop_Stroke_Opacity      => False,
      Prop_Fill_Rule           => False,
      Prop_Stroke_Linecap      => False,
      Prop_Stroke_Linejoin     => False,
      Prop_Stroke_Dasharray    => False,
      Prop_Stroke_Dashoffset   => False,
      Prop_Stroke_Miterlimit   => False,
      Prop_Border_Collapse     => True,
      Prop_Border_Spacing      => True,
      Prop_Caption_Side        => True,
      Prop_Z_Index             => True,
      Prop_Transition          => False];

   function Layout_Affecting_Diff (L, R : Resolved_Style) return Boolean is
     (for some P in CSS_Property =>
        Layout_Affecting_Properties (P) and then Property_Differs (P, L, R));

   -------------------------------------------------
   -- Font name resolution callback
   -------------------------------------------------

   type Font_Name_Resolver is access function (Name : String) return Font_Handle;
   procedure Set_Font_Name_Resolver (Resolver : Font_Name_Resolver);

   -------------------------------------------------
   -- Shorthand helpers
   -------------------------------------------------

   -- Colors
   function Set (V : Color_Value) return Opt_Text_Color.Optional renames Opt_Text_Color.Val;
   function Set_Bg (V : Color_Value) return Opt_Bg_Color.Optional renames Opt_Bg_Color.Val;
   function Set_Bg_Image (V : Background_Image_Value) return Opt_Bg_Image.Optional renames Opt_Bg_Image.Val;

   --  background-image: url(...), from the path text. An empty path,
   --  and one past Max_CSS_Text_Length, leave the property unset and
   --  report -- which is what Adi.CSS_Parser does with the declaration,
   --  so a style written either way carries the same thing.
   function Set_Bg_Image (URI : String) return Opt_Bg_Image.Optional;
   No_Text_Color : constant Opt_Text_Color.Optional := Opt_Text_Color.Cleared;
   No_Bg_Color   : constant Opt_Bg_Color.Optional   := Opt_Bg_Color.Cleared;
   No_Bg_Image   : constant Opt_Bg_Image.Optional   := Opt_Bg_Image.Cleared;

   -- Per-side values.  A whole-group value names every side at once; the
   -- element forms name one and leave the rest to the cascade.
   function Set (V : Length_Value) return Opt_Length.Optional
     renames Opt_Length.Val;
   function Set_Edge_Color (V : Color_Value) return Opt_Edge_Color.Optional
     renames Opt_Edge_Color.Val;
   function Set_Edge_Style (V : Border_Style_Kind) return Opt_Edge_Style.Optional
     renames Opt_Edge_Style.Val;

   -- Border
   function Set (V : Border_Radius_Value) return Opt_Corner_Lengths;
   function Set (V : Border_Width_Value) return Opt_Edge_Lengths;
   function Set (V : Border_Color_Value) return Opt_Edge_Colors;
   function Set (V : Border_Style_Value) return Opt_Edge_Styles;
   No_Radius       : constant Opt_Corner_Lengths := [others => Opt_Length.Cleared];
   No_Border_Width : constant Opt_Edge_Lengths   := [others => Opt_Length.Cleared];
   No_Border_Color : constant Opt_Edge_Colors    := [others => Opt_Edge_Color.Cleared];
   No_Border_Style : constant Opt_Edge_Styles    := [others => Opt_Edge_Style.Cleared];

   -- Outline
   function Set_Outline_Width (V : Length_Value) return Opt_Outline_Width.Optional renames Opt_Outline_Width.Val;
   function Set_Outline_Color (V : Color_Value) return Opt_Outline_Color.Optional renames Opt_Outline_Color.Val;
   function Set (V : Outline_Style_Kind) return Opt_Outline_Style.Optional renames Opt_Outline_Style.Val;
   function Set_Outline_Offset (V : Length_Value) return Opt_Outline_Offset.Optional renames Opt_Outline_Offset.Val;

   -- CSS_Box (padding only; use Set_Margin for margins)
   function Set (V : CSS_Box_Value) return Opt_Edge_Lengths;
   No_Box : constant Opt_Edge_Lengths := [others => Opt_Length.Cleared];

   -- Margin — accepts auto per side.  Auto_Margin centres in block layout.
   function Set_Margin (V : Margin_Value) return Opt_Margin.Optional
     renames Opt_Margin.Val;
   function Set_Margin_Side (V : Length_Value) return Opt_Margin.Optional is
     (Opt_Margin.Val (Margin (V)));
   function Set_Margin (V : CSS_Box_Value) return Opt_Margin_Sides;
   --  The mixed shorthand: any side may be auto. A formal hides the Edge
   --  literal of the same name, so the choices name it by package.
   function Set_Margin (Top, Right, Bottom, Left : Margin_Value)
     return Opt_Margin_Sides is
       ([CSS_Styles.Top    => Opt_Margin.Val (Top),
         CSS_Styles.Right  => Opt_Margin.Val (Right),
         CSS_Styles.Bottom => Opt_Margin.Val (Bottom),
         CSS_Styles.Left   => Opt_Margin.Val (Left)]);
   No_Margin : constant Opt_Margin_Sides := [others => Opt_Margin.Cleared];

   -- Size
   function Set (V : Size_Value) return Opt_Size.Optional renames Opt_Size.Val;
   function Set (V : Box_Sizing_Value) return Opt_Box_Sizing.Optional
     renames Opt_Box_Sizing.Val;
   function Set_Font (V : Length_Value) return Opt_Font_Size.Optional renames Opt_Font_Size.Val;
   No_Size      : constant Opt_Size.Optional      := Opt_Size.Cleared;
   No_Font_Size : constant Opt_Font_Size.Optional := Opt_Font_Size.Cleared;
     function Set (V : Font_Handle) return Opt_Font.Optional is
       (Opt_Font.Val ((Kind => By_Handle, Handle => V)));
     --  The whole font-family list, resolved at Resolve time. A list
     --  past Max_CSS_Text_Length leaves the property unset and reports,
     --  as Adi.CSS_Parser leaves the declaration out.
     function Set_Font_Family (Name : String) return Opt_Font.Optional;
     function Set (V : Font_Weight_Value) return Opt_Font_Weight.Optional renames Opt_Font_Weight.Val;
     function Set (V : Font_Style_Value) return Opt_Font_Style.Optional renames Opt_Font_Style.Val;
     function Set (V : Text_Decoration_Value) return Opt_Text_Decoration.Optional renames Opt_Text_Decoration.Val;
     function Set (V : List_Style_Type_Value) return Opt_List_Style_Type.Optional renames Opt_List_Style_Type.Val;
     function Set (V : List_Style_Image_Value) return Opt_List_Style_Image.Optional renames Opt_List_Style_Image.Val;

     --  list-style-type as a custom marker string, and
     --  list-style-image: url(...) from its path text. Text past
     --  Max_CSS_Text_Length leaves the property unset and reports, and
     --  so does an empty path -- what Adi.CSS_Parser does with either
     --  declaration. An empty marker is a marker, and stays set.
     function Set_List_Type (Marker : String)
       return Opt_List_Style_Type.Optional;
     function Set_List_Image (URI : String)
       return Opt_List_Style_Image.Optional;
     function Set (V : List_Style_Position_Value) return Opt_List_Style_Position.Optional renames Opt_List_Style_Position.Val;
     function Set (V : White_Space_Value) return Opt_White_Space.Optional renames Opt_White_Space.Val;
     function Set (V : Direction_Value) return Opt_Direction.Optional renames Opt_Direction.Val;
     function Set (V : Unicode_Bidi_Value) return Opt_Unicode_Bidi.Optional renames Opt_Unicode_Bidi.Val;
     function Set (V : Text_Overflow_Value) return Opt_Text_Overflow.Optional renames Opt_Text_Overflow.Val;
     function Set (V : Text_Wrap_Mode_Value) return Opt_Text_Wrap_Mode.Optional renames Opt_Text_Wrap_Mode.Val;
     function Set (V : Line_Height_Value) return Opt_Line_Height.Optional renames Opt_Line_Height.Val;

   -- Layout
   function Set (V : Display_Value) return Opt_Display.Optional renames Opt_Display.Val;
   function Set (V : Position_Value) return Opt_Position.Optional renames Opt_Position.Val;
   function Set_Top    (V : Inset_Value) return Opt_Top.Optional    renames Opt_Top.Val;
   function Set_Right  (V : Inset_Value) return Opt_Right.Optional  renames Opt_Right.Val;
   function Set_Bottom (V : Inset_Value) return Opt_Bottom.Optional renames Opt_Bottom.Val;
   function Set_Left   (V : Inset_Value) return Opt_Left.Optional   renames Opt_Left.Val;
   function Set (V : Overflow_Value) return Opt_Overflow.Optional renames Opt_Overflow.Val;

   --  `overflow: V`, which is both axes and nothing else. The one
   --  definition of the shorthand: Adi.CSS_Parser reads it for the
   --  declaration and Apply_Property reads it for Prop_Overflow.
   procedure Set_Overflow_Shorthand
     (S : in out Style_Rules; V : Overflow_Value);
   function Set_Overflow_X (V : Overflow_Value) return Opt_Overflow.Optional renames Opt_Overflow.Val;
   function Set_Overflow_Y (V : Overflow_Value) return Opt_Overflow.Optional renames Opt_Overflow.Val;
   function Set (V : Visibility_Value) return Opt_Visibility.Optional renames Opt_Visibility.Val;
   function Set (V : Float_Kind) return Opt_Float.Optional renames Opt_Float.Val;
   function Set (V : Clear_Kind) return Opt_Clear.Optional renames Opt_Clear.Val;
   function Set (V : Content_Value) return Opt_Content.Optional renames Opt_Content.Val;
   function Set (V : Mask_Size_Value) return Opt_Mask_Size.Optional renames Opt_Mask_Size.Val;
   function Set_Mask_Position (V : Object_Position_Value) return Opt_Mask_Pos.Optional
     renames Opt_Mask_Pos.Val;

   -- Visual
   function Set (V : Opacity_Value) return Opt_Opacity.Optional renames Opt_Opacity.Val;
   function Set (V : Cursor_Value) return Opt_Cursor.Optional renames Opt_Cursor.Val;
   function Set (V : Box_Shadow_Value) return Opt_Box_Shadow.Optional renames Opt_Box_Shadow.Val;

   -- Text
   function Set (V : Text_Align_Value) return Opt_Text_Align.Optional renames Opt_Text_Align.Val;
   function Set (V : Vertical_Align_Value) return Opt_Vertical_Align.Optional renames Opt_Vertical_Align.Val;

   -- Object/Image
   function Set (V : Object_Fit_Value) return Opt_Object_Fit.Optional renames Opt_Object_Fit.Val;
   function Set (V : Object_Position_Value) return Opt_Object_Pos.Optional renames Opt_Object_Pos.Val;

   -- Flexbox
   function Set (V : Flex_Direction_Value) return Opt_Flex_Dir.Optional renames Opt_Flex_Dir.Val;
   function Set (V : Flex_Wrap_Value) return Opt_Flex_Wrap.Optional renames Opt_Flex_Wrap.Val;
   function Set (V : Justify_Content_Value) return Opt_Justify.Optional renames Opt_Justify.Val;
   function Set (V : Align_Items_Value) return Opt_Align_Items.Optional renames Opt_Align_Items.Val;
   function Set (V : Align_Self_Value) return Opt_Align_Self.Optional renames Opt_Align_Self.Val;
   function Set (V : Align_Content_Value) return Opt_Align_Content.Optional renames Opt_Align_Content.Val;
   function Set_Justify_Items (V : Justify_Value) return Opt_Justify_Items.Optional
     renames Opt_Justify_Items.Val;
   function Set_Justify_Self (V : Justify_Value) return Opt_Justify_Self.Optional
     renames Opt_Justify_Self.Val;
   function Set (V : Flex_Grow_Value) return Opt_Flex_Grow.Optional renames Opt_Flex_Grow.Val;
   function Set (V : Flex_Shrink_Value) return Opt_Flex_Shrink.Optional renames Opt_Flex_Shrink.Val;
   function Set (V : Flex_Basis_Value) return Opt_Flex_Basis.Optional renames Opt_Flex_Basis.Val;
   function Set (V : Gap_Value) return Opt_Gap.Optional renames Opt_Gap.Val;
   function Set (V : Order_Value) return Opt_Order.Optional renames Opt_Order.Val;
   function Set (V : Grid_Columns_Value) return Opt_Grid_Cols.Optional renames Opt_Grid_Cols.Val;
   function Set (V : Grid_Rows_Value) return Opt_Grid_Rows.Optional renames Opt_Grid_Rows.Val;

   --  The initial list is what `none` names, so the two spellings are
   --  one value: the property's second part named and holding nothing.
   function Set (V : Grid_Tracks_Id) return Opt_Grid_Tracks.Optional is
     (if V = No_Grid_Tracks then Opt_Grid_Tracks.Cleared else Opt_Grid_Tracks.Val (V));
   function Set (V : Grid_Track_List) return Opt_Grid_Tracks.Optional is
     (Set (Tracks_Id (V)));

   function Set (V : Grid_Auto_Flow_Value) return Opt_Grid_Flow.Optional renames Opt_Grid_Flow.Val;

   function Set (V : Grid_Column_Value) return Opt_Grid_Column.Optional renames Opt_Grid_Column.Val;
   function Set (V : Grid_Row_Value) return Opt_Grid_Row.Optional renames Opt_Grid_Row.Val;
   function Set (V : Grid_Column_Span_Value) return Opt_Grid_Col_Span.Optional renames Opt_Grid_Col_Span.Val;
   function Set (V : Grid_Row_Span_Value) return Opt_Grid_Row_Span.Optional renames Opt_Grid_Row_Span.Val;
   function Set (V : Grid_Areas_Value) return Opt_Grid_Areas.Optional renames Opt_Grid_Areas.Val;
   function Set (V : Grid_Area_Value) return Opt_Grid_Area.Optional renames Opt_Grid_Area.Val;
   function Set (V : Grid_Lines_Id) return Opt_Grid_Lines.Optional renames Opt_Grid_Lines.Val;

   --  grid-template-areas from its normal form, and grid-area from a
   --  name. Text past Max_CSS_Text_Length leaves the property unset and
   --  reports, as Adi.CSS_Parser leaves the declaration out; "" is none.
   function Set_Grid_Areas (Normal : String) return Opt_Grid_Areas.Optional;
   function Set_Grid_Area (Name : String) return Opt_Grid_Area.Optional;

   -- SVG painting
   function Set_Fill (V : Paint_Id) return Opt_Fill.Optional renames Opt_Fill.Val;
   function Set_Stroke (V : Paint_Id) return Opt_Stroke.Optional renames Opt_Stroke.Val;
   function Set_Stroke_Width (V : Length_Value) return Opt_Stroke_Width.Optional
     renames Opt_Stroke_Width.Val;
   function Set_Fill_Opacity (V : Opacity_Value) return Opt_Fill_Opacity.Optional
     renames Opt_Fill_Opacity.Val;
   function Set_Stroke_Opacity (V : Opacity_Value) return Opt_Stroke_Opacity.Optional
     renames Opt_Stroke_Opacity.Val;
   function Set (V : Fill_Rule_Value) return Opt_Fill_Rule.Optional renames Opt_Fill_Rule.Val;
   function Set (V : Stroke_Linecap_Value) return Opt_Stroke_Linecap.Optional
     renames Opt_Stroke_Linecap.Val;
   function Set (V : Stroke_Linejoin_Value) return Opt_Stroke_Linejoin.Optional
     renames Opt_Stroke_Linejoin.Val;
   function Set_Stroke_Dasharray (V : Dash_Array_Id) return Opt_Stroke_Dasharray.Optional
     renames Opt_Stroke_Dasharray.Val;
   function Set_Stroke_Dashoffset (V : Length_Value) return Opt_Stroke_Dashoffset.Optional
     renames Opt_Stroke_Dashoffset.Val;
   function Set_Stroke_Miterlimit (V : Miter_Limit_Value) return Opt_Stroke_Miterlimit.Optional
     renames Opt_Stroke_Miterlimit.Val;

   -- Tables
   function Set (V : Border_Collapse_Value) return Opt_Border_Collapse.Optional
     renames Opt_Border_Collapse.Val;
   function Set (V : Caption_Side_Value) return Opt_Caption_Side.Optional
     renames Opt_Caption_Side.Val;
   function Set_Border_Spacing (V : Dash_Array_Id) return Opt_Border_Spacing.Optional
     renames Opt_Border_Spacing.Val;

   -- Stacking
   function Set (V : Z_Index_Value) return Opt_Z_Index.Optional
     renames Opt_Z_Index.Val;

   -- Animation
   function Set (V : Transition_Spec) return Opt_Transition.Optional renames Opt_Transition.Val;

   -------------------------------------------------
   -- Color Normalization Helper
   -------------------------------------------------

   function Parse_Named_Color
     (Name  : String;
      Value : out Named_Color) return Boolean;

   --  C's channels and alpha, saturated to [0, 255] and [0, 1]: a
   --  value built past them draws at the bound.
   procedure Normalize_Color (C : Color_Value;
                              R, G, B : out Natural;
                              A : out Float)
     with Post => R <= 255 and then G <= 255 and then B <= 255
                  and then A in 0.0 .. 1.0;

private

   --  An index into the rule-set store, zero for Empty_Style.
   type Rules_Handle is new Natural;

   --  A Gradient_Id's bits: an index into the global gradient store, or
   --  a local id (Adi.Value_Arenas) into an arena's; zero for none.
   function Gradient_Number is new Ada.Unchecked_Conversion (Gradient_Id, Natural);
   function To_Gradient_Id is new Ada.Unchecked_Conversion (Natural, Gradient_Id);

   --  Bit 31 set names an entry in the store for the value's own type;
   --  clear, the remaining 31 bits are the value itself. Each reader
   --  below fixes what those bits mean for its type.
   type Value_Ref is mod 2 ** 32;

   No_Value_Ref : constant Value_Ref := 0;

   --  Value arenas (Adi.Value_Arenas): a second set of the stores this
   --  package holds, per arena, freed whole. A reference or id says
   --  which set holds its value, so a reader is told nothing.
   package Arenas renames Adi.Value_Arenas;
   use type Arenas.Value_Arena;
   subtype Value_Arena is Arenas.Value_Arena;
   subtype Arena_Number is Arenas.Arena_Number;
   Global_Values : constant Value_Arena := Arenas.Global_Values;
   Scope_Values  : constant Value_Arena := Arenas.Scope_Values;

   --  Whether R names an entry in an arena.
   function Is_Local (R : Value_Ref) return Boolean is
     ((R and 16#C000_0000#) = 16#C000_0000#);

   --  The arena a value lives in, Global_Values for one of the global
   --  stores or one held in the reference.
   function Ref_Arena (R : Value_Ref) return Value_Arena is
     (if Is_Local (R) then Arenas.Arena_Of_Id (Natural (R and 16#7FFF_FFFF#))
      else Global_Values);
   function Gradient_Arena (G : Gradient_Id) return Value_Arena is
     (Arenas.Arena_Of_Id (Gradient_Number (G)));

   --  A calc() length in an arena's table (Arenas.Calc_Amount), and the
   --  local id a length names, zero for any other.
   function Local_Calc_Length (Id : Natural) return Length_Value is
     ((Amount => Arenas.Calc_Amount (Id), Unit => Calc))
   with Pre => Arenas.Is_Local_Id (Id);
   function Local_Calc_Id (L : Length_Value) return Natural is
     (if L.Unit = Calc then Arenas.Calc_Id (L.Amount) else 0);

   --  The entries an arena's stores hold: value-store entries, texts,
   --  gradients and dash lists; not calc() nodes, which Adi.CSS_Calc
   --  keeps and the budget charges. Instrumentation a test reads.
   function Arena_Value_Count (A : Value_Arena) return Natural;

   --  A's text store (the global one for Global_Values): its texts, its
   --  index's entries and its characters. Instrumentation a test reads.
   procedure Text_Figures (A : Value_Arena; Count, Keys, Chars : out Natural);

   Empty_Rules : constant Rules_Handle := 0;

   --  A slot says "set" by existing, so clearing -- named, and holding
   --  no value, which is what stops an earlier rule in the cascade
   --  showing through -- takes a spelling of its own.
   type Slot_Op is (Set_Value, Clear_Value);

   --  Prop and Part say how Val reads, and a slot is read only through
   --  the property it names, so a variant record has nothing to add --
   --  and a variant would stand as wide as the widest value rather
   --  than at these eight bytes.
   type Prop_Slot is record
      Prop : CSS_Property := CSS_Property'First;
      Part : Slot_Part    := First_Part;
      Op   : Slot_Op      := Set_Value;
      Val  : Value_Ref    := No_Value_Ref;
   end record;

   type Slot_List is array (Positive range <>) of Prop_Slot;

   subtype Slot_Array is Slot_List (1 .. Max_Rule_Slots);

   --  Ordered by property and then by part, so a merge, an inheritance
   --  pass and an interning comparison each walk the two lists once.
   type Rule_Slots is record
      Count : Natural := 0;
      Items : Slot_Array;
   end record;

   Empty_Rule_Slots : constant Rule_Slots := (others => <>);

   --  The arena a slot's value lives in, by the property that reads it:
   --  a stored reference, or an immediate carrying a text, paint or
   --  dash-array id. Global_Values when it names none.
   function Slot_Arena (E : Prop_Slot) return Value_Arena;

   --  Whether Slots name a value in an arena other than Allowed, which
   --  a list going into a store of Allowed's may not.
   function Names_Other_Arena
     (Slots : Slot_List; Allowed : Value_Arena) return Boolean;

   --  Slot lists stored elsewhere, read in place by Adi.CSS_Styles.Rule_Pools.
   function Resolve_List (Slots : Slot_List) return Resolved_Style;
   function Find (L : Slot_List; P : CSS_Property; Part : Slot_Part) return Natural;
   procedure Merge_Slots (L : in out Rule_Slots; Over : Slot_List);
   function Set_Properties (Slots : Slot_List) return CSS_Property_Set;

end Adi.CSS_Styles;
