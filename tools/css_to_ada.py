#!/usr/bin/env python3
"""
CSS to Ada Widget Style Generator

Converts CSS files to Ada code using the Adi.CSS_Styles and Adi.Widget_Styles packages.

Usage: python css_to_ada.py input.css output.ads [--package-name=My_Styles]

A Widget_Style is a four-byte handle and a Part_Style_Array twelve of
them, so the generator emits both as library-level constants: the sheet is
interned once at elaboration and every reader afterwards copies handles.
The Style_Rules each constant is built from stay expression functions,
which are called at elaboration and left behind.
"""

import math
import re
import sys
import argparse
from dataclasses import dataclass, field
from typing import Optional, Union
from enum import Enum

from css_calc import (
    absolute_px, f32, is_math_function, parse_number as calc_number, to_ada as calc_to_ada,
    viewport_unit)
import css_color
from css_spec import (
    HTML_ONLY_PROPERTIES,
    NON_NEGATIVE_PROPERTIES,
    SUPPORTED_PARTS,
    all_supported_properties,
    canonical_property_name,
    clears_to_initial,
    css_wide_keyword,
    is_supported_property,
    property_validator,
)

class WidgetState(Enum):
    NORMAL = "State_Normal"
    HOVERED = "State_Hovered"
    PRESSED = "State_Pressed"
    FOCUSED = "State_Focused"
    DISABLED = "State_Disabled"
    SELECTED = "State_Selected"


# CSS pseudo-class to Ada state mapping
PSEUDO_CLASS_MAP = {
    "hover": WidgetState.HOVERED,
    "hovered": WidgetState.HOVERED,
    "active": WidgetState.PRESSED,
    "pressed": WidgetState.PRESSED,
    "focus": WidgetState.FOCUSED,
    "focused": WidgetState.FOCUSED,
    "disabled": WidgetState.DISABLED,
    "enabled": None,  # Special handling: When_Not(State_Disabled)
    "checked": WidgetState.SELECTED,
    "selected": WidgetState.SELECTED,
}

# CSS color names to Ada Named_Color
NAMED_COLORS = {
    "black": "Black",
    "silver": "Silver",
    "gray": "Gray",
    "white": "White",
    "maroon": "Maroon",
    "red": "Red",
    "purple": "Purple",
    "fuchsia": "Fuchsia",
    "green": "Green",
    "lime": "Lime",
    "olive": "Olive",
    "yellow": "Yellow",
    "navy": "Navy",
    "blue": "Blue",
    "teal": "Teal",
    "aqua": "Aqua",
    "aliceblue": "Alice_Blue",
    "antiquewhite": "Antique_White",
    "aquamarine": "Aqua_Marine",
    "azure": "Azure",
    "beige": "Beige",
    "bisque": "Bisque",
    "blanchedalmond": "Blanched_Almond",
    "blueviolet": "Blue_Violet",
    "brown": "Brown",
    "burlywood": "Burly_Wood",
    "cadetblue": "Cadet_Blue",
    "chartreuse": "Chartreuse",
    "chocolate": "Chocolate",
    "coral": "Coral",
    "cornflowerblue": "Cornflower_Blue",
    "cornsilk": "Corn_Silk",
    "crimson": "Crimson",
    "cyan": "Cyan",
    "darkblue": "Dark_Blue",
    "darkcyan": "Dark_Cyan",
    "darkgoldenrod": "Dark_Goldenrod",
    "darkgray": "Dark_Gray",
    "darkgreen": "Dark_Green",
    "darkgrey": "Dark_Gray",
    "darkkhaki": "Dark_Khaki",
    "darkmagenta": "Dark_Magenta",
    "darkolivegreen": "Dark_Olive_Green",
    "darkorange": "Dark_Orange",
    "darkorchid": "Dark_Orchid",
    "darkred": "Dark_Red",
    "darksalmon": "Dark_Salmon",
    "darkseagreen": "Dark_Sea_Green",
    "darkslateblue": "Dark_Slate_Blue",
    "darkslategray": "Dark_Slate_Gray",
    "darkslategrey": "Dark_Slate_Grey",
    "darkturquoise": "Dark_Turquoise",
    "darkviolet": "Dark_Violet",
    "deeppink": "Deep_Pink",
    "deepskyblue": "Deep_Sky_Blue",
    "dimgray": "Dim_Gray",
    "dimgrey": "Dim_Grey",
    "dodgerblue": "Dodger_Blue",
    "firebrick": "Fire_Brick",
    "floralwhite": "Floral_White",
    "forestgreen": "Forest_Green",
    "gainsboro": "Gainsboro",
    "ghostwhite": "Ghost_White",
    "gold": "Gold",
    "goldenrod": "Goldenrod",
    "greenyellow": "Green_Yellow",
    "grey": "Gray",
    "honeydew": "Honey_Dew",
    "hotpink": "Hot_Pink",
    "indianred": "Indian_Red",
    "indigo": "Indigo",
    "ivory": "Ivory",
    "khaki": "Khaki",
    "lavender": "Lavender",
    "lavenderblush": "Lavender_Blush",
    "lawngreen": "Lawn_Green",
    "lemonchiffon": "Lemon_Chiffon",
    "lightblue": "Light_Blue",
    "lightcoral": "Light_Coral",
    "lightcyan": "Light_Cyan",
    "lightgoldenrodyellow": "Light_Goldenrod_Yellow",
    "lightgray": "Light_Gray",
    "lightgreen": "Light_Green",
    "lightgrey": "Light_Gray",
    "lightpink": "Light_Pink",
    "lightsalmon": "Light_Salmon",
    "lightseagreen": "Light_Sea_Green",
    "lightskyblue": "Light_Sky_Blue",
    "lightslategray": "Light_Slate_Gray",
    "lightslategrey": "Light_Slate_Grey",
    "lightsteelblue": "Light_Steel_Blue",
    "lightyellow": "Light_Yellow",
    "limegreen": "Lime_Green",
    "linen": "Linen",
    "magenta": "Magenta",
    "mediumaquamarine": "Medium_Aqua_Marine",
    "mediumblue": "Medium_Blue",
    "mediumorchid": "Medium_Orchid",
    "mediumpurple": "Medium_Purple",
    "mediumseagreen": "Medium_Sea_Green",
    "mediumslateblue": "Medium_Slate_Blue",
    "mediumspringgreen": "Medium_Spring_Green",
    "mediumturquoise": "Medium_Turquoise",
    "mediumvioletred": "Medium_Violet_Red",
    "midnightblue": "Midnight_Blue",
    "mintcream": "Mint_Cream",
    "mistyrose": "Misty_Rose",
    "moccasin": "Moccasin",
    "navajowhite": "Navajo_White",
    "oldlace": "Old_Lace",
    "olivedrab": "Olive_Drab",
    "orange": "Orange",
    "orangered": "Orange_Red",
    "orchid": "Orchid",
    "palegoldenrod": "Pale_Goldenrod",
    "palegreen": "Pale_Green",
    "paleturquoise": "Pale_Turquoise",
    "palevioletred": "Pale_Violet_Red",
    "papayawhip": "Papaya_Whip",
    "peachpuff": "Peach_Puff",
    "peru": "Peru",
    "pink": "Pink",
    "plum": "Plum",
    "powderblue": "Powder_Blue",
    "rosybrown": "Rosy_Brown",
    "royalblue": "Royal_Blue",
    "saddlebrown": "Saddle_Brown",
    "salmon": "Salmon",
    "sandybrown": "Sandy_Brown",
    "seagreen": "Sea_Green",
    "seashell": "Sea_Shell",
    "sienna": "Sienna",
    "skyblue": "Sky_Blue",
    "slateblue": "Slate_Blue",
    "slategray": "Slate_Gray",
    "slategrey": "Slate_Grey",
    "snow": "Snow",
    "springgreen": "Spring_Green",
    "steelblue": "Steel_Blue",
    "tan": "Tan",
    "thistle": "Thistle",
    "tomato": "Tomato",
    "turquoise": "Turquoise",
    "violet": "Violet",
    "wheat": "Wheat",
    "whitesmoke": "White_Smoke",
    "yellowgreen": "Yellow_Green",
    "rebeccapurple": "Rebecca_Purple",
    "transparent": "Transparent",
    "inherit": "Inherit",
    "currentcolor": "Current_Color",
}

# CSS display values to Ada
DISPLAY_MAP = {
    "none": "Display_None",
    "block": "Block",
    "inline": "Inline",
    "inline-block": "Inline_Block",
    "flex": "Flex",
    "inline-flex": "Inline_Flex",
    "grid": "Grid",
    "inline-grid": "Inline_Grid",
}

# CSS position values to Ada
POSITION_MAP = {
    "static": "Static",
    "relative": "Relative",
    "absolute": "Absolute",
    "fixed": "Fixed",
    "sticky": "Sticky",
}

# CSS flex-direction values to Ada
FLEX_DIRECTION_MAP = {
    "row": "Row",
    "row-reverse": "Row_Reverse",
    "column": "Column",
    "column-reverse": "Column_Reverse",
}

# CSS flex-wrap values to Ada
FLEX_WRAP_MAP = {
    "nowrap": "No_Wrap",
    "wrap": "Wrap",
    "wrap-reverse": "Wrap_Reverse",
}

# CSS justify-content values to Ada
JUSTIFY_CONTENT_MAP = {
    "normal": "Normal",
    "stretch": "Stretch",
    "flex-start": "Flex_Start",
    "start": "Flex_Start",
    "flex-end": "Flex_End",
    "end": "Flex_End",
    "center": "Center",
    "left": "Justify_Left",
    "right": "Justify_Right",
    "space-between": "Space_Between",
    "space-around": "Space_Around",
    "space-evenly": "Space_Evenly",
}

# CSS align-items values to Ada
ALIGN_ITEMS_MAP = {
    "normal": "Normal",
    "flex-start": "Flex_Start",
    "start": "Flex_Start",
    "self-start": "Self_Start",
    "flex-end": "Flex_End",
    "end": "Flex_End",
    "self-end": "Self_End",
    "center": "Center",
    "baseline": "Baseline",
    "stretch": "Stretch",
}

# CSS align-self values to Ada
ALIGN_SELF_MAP = {
    "normal": "Normal",
    "auto": "Auto",
    "flex-start": "Flex_Start",
    "start": "Flex_Start",
    "self-start": "Self_Start",
    "flex-end": "Flex_End",
    "end": "Flex_End",
    "self-end": "Self_End",
    "center": "Center",
    "baseline": "Baseline",
    "stretch": "Stretch",
}

# CSS align-content values to Ada
ALIGN_CONTENT_MAP = {
    "normal": "Normal",
    "flex-start": "Flex_Start",
    "start": "Flex_Start",
    "flex-end": "Flex_End",
    "end": "Flex_End",
    "center": "Center",
    "space-between": "Space_Between",
    "space-around": "Space_Around",
    "space-evenly": "Space_Evenly",
    "stretch": "Stretch",
}

#  justify-items and justify-self (CSS Box Alignment 3 6.2, 6.3), as
#  Adi.CSS_Parser's Parse_Justify reads them; safe and unsafe are read
#  and not kept.
JUSTIFY_POSITIONS = {
    "start": "Justify_Start", "self-start": "Justify_Self_Start", "flex-start": "Justify_Start",
    "end": "Justify_End", "self-end": "Justify_Self_End", "flex-end": "Justify_End",
    "center": "Justify_Center", "left": "Justify_Left", "right": "Justify_Right",
}
JUSTIFY_KEYWORDS = {
    "normal": "Justify_Normal", "stretch": "Justify_Stretch",
    "baseline": "Justify_Baseline", "first baseline": "Justify_Baseline",
    "last baseline": "Justify_Last_Baseline",
}
JUSTIFY_LEGACY = {
    "legacy": "Justify_Legacy",
    "legacy left": "Justify_Legacy_Left", "left legacy": "Justify_Legacy_Left",
    "legacy right": "Justify_Legacy_Right", "right legacy": "Justify_Legacy_Right",
    "legacy center": "Justify_Legacy_Center", "center legacy": "Justify_Legacy_Center",
}


def parse_justify(value: str, items: bool) -> Optional[str]:
    """justify-items (items) or justify-self, as Parse_Justify."""
    v = " ".join(value.lower().split())
    if v == "auto" and not items:
        return "Justify_Auto"
    if v in JUSTIFY_KEYWORDS:
        return JUSTIFY_KEYWORDS[v]
    if items and v in JUSTIFY_LEGACY:
        return JUSTIFY_LEGACY[v]
    for overflow in ("safe ", "unsafe "):
        if v.startswith(overflow):
            return JUSTIFY_POSITIONS.get(v[len(overflow):])
    return JUSTIFY_POSITIONS.get(v)


def unqualified(value: str, baseline: bool) -> str:
    """value, single-spaced, without safe or unsafe before a position,
    first baseline as baseline where baseline (Unqualified); "" where
    safe or unsafe stands before anything else."""
    v = " ".join(value.lower().split())
    for overflow in ("safe ", "unsafe "):
        if v.startswith(overflow):
            rest = v[len(overflow):]
            return rest if rest in ("start", "end", "self-start", "self-end",
                                    "flex-start", "flex-end", "center",
                                    "left", "right") else ""
    if baseline and v == "first baseline":
        return "baseline"
    return v


def align_value(table: dict[str, str], value: str, baseline: bool) -> Optional[str]:
    """An align-* or justify-content value as table names it."""
    return table.get(unqualified(value, baseline))


def parse_place(prop: str, value: str) -> Optional[list[str]]:
    """place-content, place-items or place-self: the align longhand,
    then the justify one, which takes the first value when the second is
    left out (CSS Box Alignment 3 5.3, 6.4, 6.5)."""
    words = value.lower().split()

    def both(first: str, second: str) -> Optional[list[str]]:
        if prop == "place-content":
            align = align_value(ALIGN_CONTENT_MAP, first, False)
            justify = align_value(JUSTIFY_CONTENT_MAP, second, False)
            if align and justify:
                return [f"Align_Content ({align})", f"Justify_Content ({justify})"]
        elif prop == "place-items":
            align = align_value(ALIGN_ITEMS_MAP, first, True)
            justify = parse_justify(second, True)
            if align and justify and not justify.startswith("Justify_Legacy"):
                return [f"Align_Items ({align})", f"Justify_Items ({justify})"]
        else:
            align = align_value(ALIGN_SELF_MAP, first, True)
            justify = parse_justify(second, False)
            if align and justify:
                return [f"Align_Self ({align})", f"Justify_Self ({justify})"]
        return None

    #  Either half may be words: the first split both read is taken,
    #  then the value as both, as Adi.CSS_Parser reads it.
    for k in range(1, len(words)):
        steps = both(" ".join(words[:k]), " ".join(words[k:]))
        if steps:
            return steps
    if words:
        joined = " ".join(words)
        return both(joined, joined)
    return None


# CSS border-style values to Ada
BORDER_STYLE_MAP = {
    "none": "None_Style",
    "hidden": "Hidden",
    "dotted": "Dotted",
    "dashed": "Dashed",
    "solid": "Solid",
    "double": "Double",
    "groove": "Groove",
    "ridge": "Ridge",
    "inset": "Inset",
    "outset": "Outset",
}

# CSS font-weight values to Ada
FONT_WEIGHT_MAP = {
    "100": "Weight_Thin",
    "thin": "Weight_Thin",
    "200": "Weight_Extra_Light",
    "extra-light": "Weight_Extra_Light",
    "ultralight": "Weight_Extra_Light",
    "300": "Weight_Light",
    "light": "Weight_Light",
    "400": "Weight_Normal",
    "normal": "Weight_Normal",
    "500": "Weight_Medium",
    "medium": "Weight_Medium",
    "600": "Weight_Semi_Bold",
    "semi-bold": "Weight_Semi_Bold",
    "semibold": "Weight_Semi_Bold",
    "700": "Weight_Bold",
    "bold": "Weight_Bold",
    "800": "Weight_Extra_Bold",
    "extra-bold": "Weight_Extra_Bold",
    "extrabold": "Weight_Extra_Bold",
    "900": "Weight_Black",
    "black": "Weight_Black",
    "bolder": "Weight_Bolder",
    "lighter": "Weight_Lighter",
}

# CSS font-style values to Ada
FONT_STYLE_MAP = {
    "normal": "Style_Normal",
    "italic": "Style_Italic",
    "oblique": "Style_Oblique",
}

# CSS text-align values to Ada
TEXT_ALIGN_MAP = {
    "left": "Text_Left",
    "right": "Text_Right",
    "center": "Text_Center",
    "justify": "Text_Justify",
    "start": "Text_Start",
    "end": "Text_End",
}

# CSS vertical-align values to Ada
VERTICAL_ALIGN_MAP = {
    "baseline": "VA_Baseline",
    "top": "VA_Top",
    "middle": "VA_Middle",
    "bottom": "VA_Bottom",
    "text-top": "VA_Text_Top",
    "text-bottom": "VA_Text_Bottom",
    "sub": "VA_Sub",
    "super": "VA_Super",
}

# text-decoration's lines, and Ada's literal for each set of them
TEXT_DECORATION_LINES = {"underline": 1, "overline": 2, "line-through": 4}
TEXT_DECORATION_SETS = [
    "Decoration_None",
    "Decoration_Underline",
    "Decoration_Overline",
    "Decoration_Underline_Overline",
    "Decoration_Line_Through",
    "Decoration_Underline_Line_Through",
    "Decoration_Overline_Line_Through",
    "Decoration_All_Lines",
]

# CSS white-space values to Ada
WHITE_SPACE_MAP = {
    "normal": "WS_Normal",
    "nowrap": "WS_Nowrap",
    "pre": "WS_Pre",
    "pre-wrap": "WS_Pre_Wrap",
    "pre-line": "WS_Pre_Line",
}

# CSS direction values to Ada
DIRECTION_MAP = {
    "ltr": "Dir_LTR",
    "rtl": "Dir_RTL",
}

# CSS unicode-bidi values to Ada
UNICODE_BIDI_MAP = {
    "normal": "Bidi_Normal",
    "embed": "Bidi_Embed",
    "isolate": "Bidi_Isolate",
    "bidi-override": "Bidi_Override",
    "isolate-override": "Bidi_Isolate_Override",
    "plaintext": "Bidi_Plaintext",
}

# SVG painting keywords to Ada (SVG 2 §13.4.2, §13.5.4, §13.5.5)
FILL_RULE_MAP = {
    "nonzero": "Fill_Nonzero",
    "evenodd": "Fill_Evenodd",
}

STROKE_LINECAP_MAP = {
    "butt": "Cap_Butt",
    "round": "Cap_Round",
    "square": "Cap_Square",
}

STROKE_LINEJOIN_MAP = {
    "miter": "Join_Miter",
    "round": "Join_Round",
    "bevel": "Join_Bevel",
}

# CSS text-overflow values to Ada
TEXT_OVERFLOW_MAP = {
    "clip": "Overflow_Clip",
    "ellipsis": "Overflow_Ellipsis",
}

# CSS text-wrap-mode values to Ada
TEXT_WRAP_MODE_MAP = {
    "wrap": "TWM_Wrap",
    "nowrap": "TWM_Nowrap",
}

# CSS object-fit values to Ada
OBJECT_FIT_MAP = {
    "fill": "Fit_Fill",
    "contain": "Fit_Contain",
    "cover": "Fit_Cover",
    "none": "Fit_None",
    "scale-down": "Fit_Scale_Down",
}

# CSS overflow values to Ada
OVERFLOW_MAP = {
    "visible": "Overflow_Visible",
    "hidden": "Overflow_Hidden",
    "scroll": "Overflow_Scroll",
    "auto": "Overflow_Auto",
    "clip": "Overflow_Clip",
}

# CSS cursor values to Ada
OUTLINE_STYLE_MAP = {
    "none": "Outline_None",
    "solid": "Outline_Solid",
    "dashed": "Outline_Dashed",
    "dotted": "Outline_Dotted",
}

CURSOR_MAP = {
    "auto": "Cursor_Auto",
    "default": "Cursor_Default",
    "pointer": "Cursor_Pointer",
    "text": "Cursor_Text",
    "move": "Cursor_Move",
    "not-allowed": "Cursor_Not_Allowed",
    "wait": "Cursor_Wait",
    "crosshair": "Cursor_Crosshair",
    "grab": "Cursor_Grab",
    "grabbing": "Cursor_Grabbing",
    "ns-resize": "Cursor_Resize_NS",
    "ew-resize": "Cursor_Resize_EW",
    "nesw-resize": "Cursor_Resize_NESW",
    "nwse-resize": "Cursor_Resize_NWSE",
}

# CSS visibility values to Ada
VISIBILITY_MAP = {
    "visible": "Visibility_Visible",
    "hidden": "Visibility_Hidden",
    "collapse": "Visibility_Collapse",
}

# CSS list-style-type values to Ada
LIST_STYLE_TYPE_MAP = {
    "none": "List_Style_None",
    "disc": "List_Style_Disc",
    "circle": "List_Style_Circle",
    "square": "List_Style_Square",
    "decimal": "List_Style_Decimal",
}

# CSS list-style-position values to Ada
LIST_STYLE_POSITION_MAP = {
    "outside": "List_Outside",
    "inside": "List_Inside",
}

@dataclass
class ParsedLength:
    amount: float
    unit: str  # "Px", "Dip", "Em", "Root_Em", "Pct", "Calc"
    # The Adi.CSS_Calc.Expr building a kept expression, for "Calc".
    expr: Optional[str] = None


@dataclass
class ParsedColor:
    kind: str  # "named", "rgb", "rgba"
    name: Optional[str] = None
    r: Optional[int] = None
    g: Optional[int] = None
    b: Optional[int] = None
    a: Optional[float] = None


@dataclass
class ParsedGradientStop:
    color: ParsedColor
    position: Optional[float] = None  # None = auto-distributed


@dataclass
class ParsedLinearGradient:
    angle: float  # CSS degrees: 0=to top, 90=to right, 180=to bottom
    stops: list[ParsedGradientStop]


@dataclass
class PropertyCondition:
    """A [severity] or [severity="critical"] condition on a selector.

    `value` of None is the existence form: the widget names the property,
    whatever it is set to. `negated` is what :not() around the bracket
    spells, which is the only way CSS says "anything but".
    """
    name: str
    value: Optional[str] = None
    negated: bool = False

    def key(self) -> str:
        prefix = "Not_Prop" if self.negated else "Prop"
        return f"{prefix}_{self.name}" if self.value is None \
            else f"{prefix}_{self.name}_{self.value}"

    def variable_part(self) -> str:
        prefix = "Not_Prop" if self.negated else "Prop"
        base = to_ada_identifier(self.name)
        if self.value is None:
            return f"{prefix}_{base}"
        return f"{prefix}_{base}_{to_ada_identifier(self.value)}"


@dataclass
class ParsedSelector:
    name: str
    selector_type: str = "class"  # "class", "id", "tag"
    part_kind: str = "Main_Part"
    widget_states: list[WidgetState] = field(default_factory=list)
    widget_negated_states: list[WidgetState] = field(default_factory=list)
    part_states: list[WidgetState] = field(default_factory=list)
    part_negated_states: list[WidgetState] = field(default_factory=list)
    property_conditions: list[PropertyCondition] = field(default_factory=list)

    def get_unique_key(self) -> str:
        """Generate unique key for this selector's state combination"""
        parts = (
            sorted([f"Widget_{s.name}" for s in self.widget_states]) +
            sorted([f"Widget_Not_{s.name}" for s in self.widget_negated_states]) +
            sorted([f"Part_{s.name}" for s in self.part_states]) +
            sorted([f"Part_Not_{s.name}" for s in self.part_negated_states]) +
            sorted([c.key() for c in self.property_conditions])
        )
        return "_".join(parts)


@dataclass
class ParsedRule:
    selector: ParsedSelector
    properties: dict[str, str]
    #  The @media block it is in, by its number in the sheet, and that
    #  block's query list. 0 for none.
    media_block: int = 0
    media: str = ""


@dataclass
class TypedCustomProperty:
    name: str
    ada_name: str
    ada_type: str
    ada_expr: str


@dataclass
class ParsedStylesheet:
    rules: list[ParsedRule]
    custom_properties: dict[str, str] = field(default_factory=dict)
    root_properties: dict[str, str] = field(default_factory=dict)


@dataclass
class CssDiagnostic:
    code: str
    message: str
    selector: str = ""
    property_name: str = ""
    property_value: str = ""


@dataclass
class PartStyleGroup:
    """Rules for a single widget part"""
    part_kind: str
    base_rule: Optional[ParsedRule] = None
    state_rules: list[ParsedRule] = field(default_factory=list)


@dataclass
class WidgetStyleGroup:
    """Groups rules for the same widget, split by part"""
    name: str
    selector_type: str = "class"
    parts: dict[str, PartStyleGroup] = field(default_factory=dict)
    media_block: int = 0
    media: str = ""
    #  Which of its selector's groups, in sheet order
    number: int = 1

    @property
    def bundle(self) -> str:
        """The start of its constants' names: numbered but for a
        selector's first group outside @media."""
        name = f"{to_ada_identifier(self.name)}_{selector_label(self.selector_type)}"
        if self.number == 1 and not self.media:
            return name
        return f"{name}_{self.number}"


#  Adi.Widget_Styles.Max_Style_Rules in src/adi-widget_styles.ads. A
#  Widget_Style holds that many state rules; Add_Rule raises past it, so
#  a longer .On chain would fail wherever the generated style is built.
MAX_STYLE_RULES = 16


class StyleRuleLimitError(Exception):
    """A selector carries more state rules than a Widget_Style holds."""


#  Adi.Widget_Styles.Max_Chain_Slots in src/adi-widget_styles.ads. One
#  chain buffer holds that many steps over all the rules the chain
#  names; a step past it is dropped and reported at run time, so the
#  generator refuses the sheet here instead. A chain also holds one
#  buffer of the Max_Open_Chains the pool lends, which a generated
#  constant cannot outrun: it opens one chain and closes it at .Build
#  before the next declaration starts.
MAX_CHAIN_SLOTS = 64


class ChainTooLong(Exception):
    """A selector-and-part names more properties than one chain holds."""


class PropertyPackageMissing(Exception):
    """A stylesheet selects on widget properties and named no package for them."""


#  A CSS <number> (CSS Syntax 3 §4.3.12), as Adi.CSS_Parser's
#  Parse_Number reads it: `.5` and `1e3`, not `5.`, `1_0`, `inf` or `nan`.
CSS_NUMBER = r'[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?'


def parse_css_number(text: str) -> Optional[float]:
    """A CSS <number>, None where the syntax refuses it or no Float
    holds it."""
    t = text.strip()
    if not re.fullmatch(CSS_NUMBER, t):
        return None
    v = float(t)
    return v if math.isfinite(v) else None


def number_value(text: str, least: float = -math.inf) -> Optional[float]:
    """A <number> no less than least, None for any other text: a literal,
    or a math function, which is taken as least below it (CSS Values 4,
    10.12)."""
    v = parse_css_number(text)
    if v is not None:
        return v if v >= least else None
    if not is_math_function(text):
        return None
    v = calc_number(text.lower())
    return None if v is None else max(least, v)


def integer_value(text: str) -> Optional[int]:
    """An <integer>, a math function's rounded to the nearest, half up,
    within Ada's Integer (CSS Values 4, 10.9)."""
    if is_math_function(text):
        v = number_value(text)
        return None if v is None else max(-2**31, min(2**31 - 1, math.floor(v + 0.5)))
    try:
        return int(text)
    except ValueError:
        return None


def parse_length(value: str) -> Optional[ParsedLength]:
    """Parse a CSS length value like '10px', '1.5em', '50%'"""
    value = value.strip().lower()

    if is_math_function(value):
        built = calc_to_ada(value)
        if built is None:
            return None
        kind, amount, code = built
        if kind == "length":
            return ParsedLength(amount, code)
        return ParsedLength(0.0, "Calc", code)

    if value == "0":
        return ParsedLength(0.0, "Px")
    
    match = re.match(
        r'^(' + CSS_NUMBER + r')(pix|px|em|rem|%|dip|dp|ex|ch|[a-z]+)?$', value)
    if not match:
        return None
    
    amount = float(match.group(1))
    if not math.isfinite(amount):
        return None
    unit_str = match.group(2) or "px"
    px = absolute_px(amount, unit_str)
    if px is not None:
        return ParsedLength(px, "Px")
    if unit_str not in ("pix", "px", "em", "rem", "%", "dip", "dp", "ex", "ch"):
        unit_str = viewport_unit(unit_str)
        if unit_str is None:
            return None
    if unit_str in ("ex", "ch"):
        # Half an em, as Adi.CSS_Parser reads them.
        return ParsedLength(amount * 0.5, "Em")
    
    unit_map = {
        "px": "Px",
        "pix": "Pix",
        "dip": "Dip",
        "dp": "Dip",
        "em": "Em",
        "rem": "Root_Em",
        "%": "Pct",
        "vw": "Vw",
        "vh": "Vh",
        "vmin": "Vmin",
        "vmax": "Vmax",
    }
    
    unit = unit_map.get(unit_str, "Px")
    return ParsedLength(amount, unit)


def is_negative_length(token: str) -> bool:
    """Whether token is a length or a number below zero as written: a
    calc() that comes out negative is left to the layout."""
    length = parse_length(token) if token.startswith("-") else None
    return length is not None and length.amount < 0.0


def _finite(text: str) -> float:
    """A CSS <number> (parse_css_number); ValueError where it is none."""
    v = parse_css_number(text)
    if v is None:
        raise ValueError(text)
    return v


def _ada_int(text: str) -> int:
    """A whole number as Ada's Integer'Value reads it, or 0 past
    Integer'Last: every caller takes 0 as no value."""
    v = int(text)
    return v if v <= 2**31 - 1 else 0


#  Adi.Grid_Lines' limits.
GRID_MAX_NAME_LENGTH = 64
GRID_MAX_NAMES_PER_LINE = 8
GRID_MAX_TEMPLATE_NAMES = 48
GRID_MAX_NAMED_LINE = 65_537

_GRID_RESERVED_NAMES = {"span", "auto", "initial", "inherit", "unset",
                        "default", "revert", "revert-layer"}

_CSS_SPACE = " \t\n\r\f"


def _ascii_lower(text: str) -> str:
    """Lower case as Ada's To_Lower does it on the ASCII letters, so the
    lowered text keeps the indices of the text as written."""
    return "".join(c.lower() if c.isascii() else c for c in text)


def _is_name_start(c: str) -> bool:
    return c.isascii() and (c.isalpha() or c == "_") or ord(c) >= 128


def is_grid_line_name(text: str) -> bool:
    """A <custom-ident> a grid line or placement can name, as
    Adi.Grid_Lines.Is_Name reads it."""
    if not text or len(text.encode("utf-8")) > GRID_MAX_NAME_LENGTH:
        return False
    if not all(_is_name_start(c) or c in "0123456789-" for c in text):
        return False
    if text[0] == "-":
        if len(text) < 2 or not (text[1] == "-" or _is_name_start(text[1])):
            return False
    elif not _is_name_start(text[0]):
        return False
    return _ascii_lower(text) not in _GRID_RESERVED_NAMES


class _LineNames:
    """A track list's names in Adi.Grid_Lines' normal form, gathered in
    line order as Adi.Grid_Lines.Name_Builder gathers them."""

    def __init__(self) -> None:
        self.groups: list[tuple[int, list[str]]] = []
        self.total = 0
        self.ok = True

    def add(self, line: int, name: str) -> None:
        if not self.ok:
            return
        last = self.groups[-1][0] if self.groups else 0
        if line > GRID_MAX_NAMED_LINE or line < last:
            self.ok = False
            return
        if line == last:
            group = self.groups[-1][1]
            if name not in group:
                group.append(name)
                self.total += 1
        else:
            self.groups.append((line, [name]))
            self.total += 1
        if (len(self.groups[-1][1]) > GRID_MAX_NAMES_PER_LINE
                or self.total > GRID_MAX_TEMPLATE_NAMES):
            self.ok = False

    def normal_form(self) -> str:
        return "/".join(f"{line} " + " ".join(names) for line, names in self.groups)


#  Adi.CSS_Styles.Max_Grid_Tracks: past it a list gives up its sizes and
#  its count stands alone.
MAX_GRID_TRACKS = 16

#  A track as its Ada expression, and whether it is CSS's <fixed-size>.
Track = tuple[str, bool]

_BREADTH_KINDS = {"auto": "By_Auto", "min-content": "By_Min_Content",
                  "max-content": "By_Max_Content"}
_KEYWORD_TRACKS = {"By_Auto": "Auto_Track", "By_Min_Content": "Min_Content_Track",
                   "By_Max_Content": "Max_Content_Track"}


def _parse_track_breadth(t: str) -> Optional[tuple[str, str]]:
    """A <track-breadth> as its Adi.CSS_Styles.Track_Size_Kind and its
    factor or length in Ada, as Adi.CSS_Parser.Parse_Track_Breadth."""
    t = t.strip(" \t\n\r").lower()
    if t in _BREADTH_KINDS:
        return (_BREADTH_KINDS[t], "")
    if t.endswith("fr"):
        factor = parse_css_number(t[:-2])
        return ("By_Flex", format_float(factor)) if factor is not None and factor >= 0.0 else None
    #  A number but 0 is no length here, nor is a negative one; what a
    #  calc() folds to is held to zero.
    length = parse_length(t)
    if length is None or parse_css_number(t) not in (None, 0.0):
        return None
    if length.unit != "Calc" and length.amount < 0.0:
        if not is_math_function(t):
            return None
        length = ParsedLength(0.0, length.unit)
    return ("By_Length", generate_length_ada(length))


def _parse_track_size(t: str) -> Optional[Track]:
    """A <track-size>, as Adi.CSS_Parser.Parse_Track_Size reads it."""
    def bound(kind: str, value: str) -> str:
        return f"({kind}, {value})" if value else f"(Kind => {kind})"

    if len(t) > 8 and t.startswith("minmax(") and t.endswith(")"):
        inner = t[7:-1]
        first = _first_list_item(inner)
        low = _parse_track_breadth(first)
        high = _parse_track_breadth(inner[len(first) + 1:]) if first != inner else None
        if low is None or high is None or low[0] == "By_Flex":
            return None
        if low == high:
            return _parse_track_size(first.strip(" \t\n\r"))
        return (f"Minmax_Track ({bound(*low)}, {bound(*high)})",
                "By_Length" in (low[0], high[0]))
    if len(t) > 13 and t.startswith("fit-content(") and t.endswith(")"):
        limit = _parse_track_breadth(t[12:-1])
        if limit is None or limit[0] != "By_Length":
            return None
        return (f"Fit_Content_Track ({limit[1]})", False)
    size = _parse_track_breadth(t)
    if size is None:
        return None
    kind, value = size
    if kind == "By_Length":
        return (f"Length_Track ({value})", True)
    if kind == "By_Flex":
        return (f"Fr_Track ({value})", False)
    return (_KEYWORD_TRACKS[kind], False)


def _track_token_end(v: str, i: int, hi: int) -> int:
    """Past the track token starting at v[i]: a function to its closing
    parenthesis, else up to a space, a bracket or a quote."""
    depth = 0
    for k in range(i, hi):
        if v[k] == "(":
            depth += 1
        elif v[k] == ")":
            if depth <= 1:
                return k + 1
            depth -= 1
        elif depth == 0 and k > i and (v[k] in _CSS_SPACE or v[k] in "[]\"'"):
            return k
    return hi


@dataclass
class GridTracks:
    """A track list: how many tracks it names, their Ada expressions
    where they are held, its lines' names in Adi.Grid_Lines' normal form
    and its auto-repeat (kind, first, last, names)."""
    count: int = 0
    tracks: list[str] = field(default_factory=list)
    names: str = ""
    repeat: Optional[tuple[str, int, int, str]] = None

    def ada(self) -> str:
        if not self.tracks:
            return (f"(Names => {_line_names_ada(self.names)}, others => <>)"
                    if self.names else "Default_Grid_Track_List")
        runs: list[list] = []
        for i, track in enumerate(self.tracks, 1):
            if runs and runs[-1][2] == track:
                runs[-1][1] = i
            else:
                runs.append([i, i, track])
        text = ", ".join(f"{a} => {t}" if a == b else f"{a} .. {b} => {t}" for a, b, t in runs)
        more = f", {_line_names_ada(self.names)}" if self.names else ""
        if self.repeat:
            kind, first, last, names = self.repeat
            more += f", Repeat => ({kind}, {first}, {last}, {_line_names_ada(names)})"
        return f"Track_List ([{text}]{more})"


def parse_tracks(value: str, used: str = "columns") -> Optional[GridTracks]:
    """A track list written for "columns" or "rows", a template; for
    "areas", a template beside area strings; or for "auto",
    grid-auto-columns and -rows. None where the grammar refuses it.
    Adi.CSS_Parser.Parse_Tracks reads the same."""
    src = value.strip(" \t\n\r")
    v = _ascii_lower(src)
    template = used in ("columns", "rows")
    if not v:
        return None
    if template and v == "none":
        return GridTracks()
    if template and re.match(r"^\+?[0-9]+$", v) and (n := _ada_int(v)) != 0:
        #  As many equal columns; rows sized by their content. 0 is a length.
        equal = used == "columns" and n <= MAX_GRID_TRACKS
        return GridTracks(n, ["Fr_Track (1.0)"] * n if equal else [])

    count = 0
    tracks: list[Track] = []
    names = _LineNames()
    pattern = _LineNames()
    repeat: Optional[tuple[str, int, int, str]] = None
    before = 0
    natural_last = 2**31 - 1

    def read_names(first: int, last: int, to: _LineNames, offset: int) -> bool:
        if count >= GRID_MAX_NAMED_LINE or used == "auto":
            return False
        for word in re.split(r"[ \t\n\r\f]+", src[first:last]):
            if not word:
                continue
            if not is_grid_line_name(word):
                return False
            to.add(count - offset + 1, word)
        return to.ok

    def read_repeat(token: str, at: int) -> bool:
        """repeat(N, list), token the whole of it, from v[at]."""
        nonlocal count, repeat, before
        comma = token.find(",")
        if not template or comma < 0 or comma + 1 > len(token) - 2:
            return False
        times = token[7:comma].strip(" \t\n\r")
        lo, hi = at + comma + 1, at + len(token) - 1
        if times in ("auto-fill", "auto-fit"):
            before = count
            if (repeat is not None or not read_list(lo, hi, "auto-repeat")
                    or count > MAX_GRID_TRACKS):
                return False
            repeat = ("Auto_Fill" if times == "auto-fill" else "Auto_Fit",
                      before + 1, count, pattern.normal_form())
            return True
        reps = _ada_int(times) if re.match(r"^\+?[0-9]+$", times) else 0
        for r in range(1, reps + 1):
            count_before = count
            named_before = names.normal_form()
            if not read_list(lo, hi, "repeat"):
                return False
            if (count > MAX_GRID_TRACKS and r < reps
                    and names.normal_form() == named_before):
                each = count - count_before
                count = min(natural_last, count + (reps - r) * each)
                break
        return reps > 0

    def read_list(lo: int, hi: int, place: str) -> int:
        """The sizes v[lo:hi] names, 0 where it is refused."""
        nonlocal count
        i = lo
        sizes = 0
        named = False
        while i < hi:
            if v[i] in _CSS_SPACE:
                i += 1
            elif v[i] == "[":
                close = v.find("]", i, hi)
                to, offset = (pattern, before) if place == "auto-repeat" else (names, 0)
                if close < 0 or named or not read_names(i + 1, close, to, offset):
                    return 0
                named = True
                i = close + 1
            else:
                end = _track_token_end(v, i, hi)
                token = v[i:end]
                if len(token) > 7 and token.startswith("repeat(") and token.endswith(")"):
                    if place != "outside" or not read_repeat(token, i):
                        return 0
                else:
                    track = _parse_track_size(token)
                    if track is None:
                        return 0
                    count = min(natural_last, count + 1)
                    if count <= MAX_GRID_TRACKS:
                        tracks.append(track)
                sizes += 1
                named = False
                i = end
        return sizes

    if not read_list(0, len(v), "outside"):
        return None
    if repeat is not None and not all(fixed for _, fixed in tracks):
        return None
    if count > MAX_GRID_TRACKS:
        if used == "auto" or repeat is not None:
            return None
        return GridTracks(count, names="" if used == "columns" else names.normal_form())
    codes = [code for code, _ in tracks]
    if used == "auto" and codes == ["Auto_Track"]:
        return GridTracks()
    return GridTracks(count, codes, names.normal_form(), repeat)


@dataclass
class GridParts:
    """What the grid shorthand sets, each at its initial value."""
    columns: GridTracks = field(default_factory=GridTracks)
    rows: GridTracks = field(default_factory=GridTracks)
    auto_columns: GridTracks = field(default_factory=GridTracks)
    auto_rows: GridTracks = field(default_factory=GridTracks)
    areas: str = ""
    flow: str = "Flow_Row"


def _slash_in(v: str) -> int:
    """The first '/' outside quotes and parentheses, -1 for none."""
    depth, quote = 0, ""
    for i, c in enumerate(v):
        if quote:
            quote = "" if c == quote else quote
        elif c in "\"'":
            quote = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth = max(depth, 1) - 1
        elif c == "/" and depth == 0:
            return i
    return -1


def _parse_area_rows(v: str) -> Optional[GridParts]:
    """[ names? string size? names? ]+, as Adi.CSS_Parser.Parse_Area_Rows:
    a row without a size is auto."""
    strings: list[str] = []
    sizes: list[str] = []
    unsized = False
    groups = 1
    i = 0
    while i < len(v):
        c = v[i]
        if c in _CSS_SPACE:
            i += 1
            continue
        if c in "\"'[":
            end = v.find("]" if c == "[" else c, i + 1) + 1
            if end == 0:
                return None
            if unsized:
                sizes.append("auto")
            unsized = c != "["
            groups = groups + 1 if c == "[" else 0
            if groups > 2:
                return None
        elif unsized:
            end = _track_token_end(v, i, len(v))
            unsized = False
        else:
            return None
        if c == "[" and sizes and sizes[-1].endswith("]"):
            #  Both groups name the one line between the rows.
            sizes[-1] = sizes[-1][:-1] + " " + v[i + 1:end]
        else:
            (strings if c in "\"'" else sizes).append(v[i:end])
        i = end
    if groups == 2:
        return None
    if unsized:
        sizes.append("auto")
    areas = grid_areas_normal_form(" ".join(strings))
    rows = parse_tracks(" ".join(sizes), "areas")
    if areas is None or not css_text_fits(areas) or rows is None:
        return None
    return GridParts(rows=rows, areas=areas)


def parse_grid_template(value: str) -> Optional[GridParts]:
    """grid-template, as Adi.CSS_Parser.Parse_Grid_Template reads it."""
    slash = _slash_in(value)
    rows_text = value if slash < 0 else value[:slash]
    cols_text = None if slash < 0 else value[slash + 1:]
    if cols_text is None and value.strip().lower() == "none":
        return GridParts()
    if "'" in rows_text or '"' in rows_text:
        parts = _parse_area_rows(rows_text)
        if parts is None or cols_text is None:
            return parts
        columns = parse_tracks(cols_text, "areas")
    elif cols_text is None:
        return None
    else:
        rows = parse_tracks(rows_text, "rows")
        parts = GridParts(rows=rows) if rows is not None else None
        columns = parse_tracks(cols_text, "columns")
    if parts is None or columns is None:
        return None
    parts.columns = columns
    return parts


def parse_grid(value: str) -> Optional[GridParts]:
    """grid, as Adi.CSS_Parser.Parse_Grid reads it."""
    parts = parse_grid_template(value)
    if parts is not None:
        return parts
    slash = _slash_in(value)
    if slash < 0:
        return None

    def read_flow(text: str) -> Optional[tuple[str, GridTracks]]:
        words = " ".join(text.lower().split()) + " "
        for start, dense in (("auto-flow dense ", "_Dense"), ("dense auto-flow ", "_Dense"),
                             ("auto-flow ", "")):
            if words.startswith(start):
                rest = words[len(start):]
                tracks = parse_tracks(rest, "auto") if rest else GridTracks()
                return None if tracks is None else (dense, tracks)
        return None

    left, right = value[:slash], value[slash + 1:]
    flow = read_flow(left)
    if flow is not None:
        columns = parse_tracks(right, "columns")
        return None if columns is None else GridParts(
            columns=columns, auto_rows=flow[1], flow="Flow_Row" + flow[0])
    flow = read_flow(right)
    rows = parse_tracks(left, "rows")
    if flow is None or rows is None:
        return None
    return GridParts(rows=rows, auto_columns=flow[1], flow="Flow_Column" + flow[0])


#  grid-auto-flow to Adi.CSS_Styles.Grid_Auto_Flow_Value.
GRID_AUTO_FLOW_MAP = {
    "row": "Flow_Row", "column": "Flow_Column",
    "dense": "Flow_Row_Dense", "row dense": "Flow_Row_Dense", "dense row": "Flow_Row_Dense",
    "column dense": "Flow_Column_Dense", "dense column": "Flow_Column_Dense",
}


def parse_grid_track_property(prop: str, value: str) -> Optional[list[str]]:
    """The composer steps of a declaration naming tracks: a shorthand sets
    every value it covers. None where the grammar refuses value."""
    if prop == "grid-auto-flow":
        flow = GRID_AUTO_FLOW_MAP.get(" ".join(value.lower().split()))
        return None if flow is None else [f"Grid_Auto_Flow ({flow})"]
    if prop in ("grid", "grid-template"):
        parts = parse_grid(value) if prop == "grid" else parse_grid_template(value)
    else:
        axis = "columns" if prop.endswith("columns") else "rows"
        auto = prop.startswith("grid-auto-")
        tracks = parse_tracks(value, "auto" if auto else axis)
        parts = None if tracks is None else GridParts(**{("auto_" if auto else "") + axis: tracks})
    if parts is None:
        return None
    fields = []
    if prop in ("grid", "grid-template", "grid-template-rows"):
        fields += [f"Grid_Rows (Grid_Rows_Value ({parts.rows.count}))",
                   f"Grid_Rows ({parts.rows.ada()})"]
    if prop in ("grid", "grid-template", "grid-template-columns"):
        fields += [f"Grid_Columns (Grid_Columns_Value ({parts.columns.count}))",
                   f"Grid_Columns ({parts.columns.ada()})"]
    if prop in ("grid", "grid-template"):
        fields.append(_grid_areas_field(parts.areas))
    if prop in ("grid", "grid-auto-rows"):
        fields.append(f"Grid_Auto_Rows ({parts.auto_rows.ada()})")
    if prop in ("grid", "grid-auto-columns"):
        fields.append(f"Grid_Auto_Columns ({parts.auto_columns.ada()})")
    if prop == "grid":
        fields.append(f"Grid_Auto_Flow ({parts.flow})")
    return fields


def _grid_areas_field(normal: str) -> str:
    if not normal:
        return "Grid_Template_Areas (No_Grid_Areas)"
    quoted = " ".join(f"'{row}'" for row in normal.split("/"))
    return f'Grid_Template_Areas ("{quoted}")'


def _css_integer(text: str) -> Optional[int]:
    """A CSS <integer>, saturating at Integer's range as
    Adi.CSS_Parser.CSS_Integer does."""
    if not re.match(r"^[+-]?[0-9]+$", text):
        return None
    return max(-2**31, min(2**31 - 1, int(text)))


def parse_grid_line(text: str) -> Optional[tuple[int, str, bool]]:
    """One <grid-line> as (number, name, span), (0, "", False) for auto;
    None where the grammar rejects it. Adi.CSS_Parser.Parse_Grid_Line
    reads the same grammar."""
    words = [w for w in re.split(r"[ \t\n\r]+", text) if w]
    if not words or len(words) > 3:
        return None
    if len(words) == 1 and _ascii_lower(words[0]) == "auto":
        return (0, "", False)
    span = False
    if _ascii_lower(words[0]) == "span":
        span, words = True, words[1:]
    elif _ascii_lower(words[-1]) == "span":
        span, words = True, words[:-1]
    if not words or len(words) > 2:
        return None
    number, name = 0, ""
    for word in words:
        n = _css_integer(word)
        if n is not None:
            if number != 0 or n == 0 or (span and n < 0):
                return None
            number = n
        elif is_grid_line_name(word):
            if name:
                return None
            name = word
        else:
            return None
    if span and number == 0:
        number = 1
    return (number, name, span)


#  Adi.CSS_Styles.Grid_Line_Edge, grid-area's order.
GRID_LINE_EDGES = ("Row_Start_Line", "Column_Start_Line",
                   "Row_End_Line", "Column_End_Line")


def parse_grid_placement_lines(
    value: str, edges: tuple[str, ...]
) -> Optional[dict[str, tuple[int, str, bool]]]:
    """The lines a placement declaration sets over edges (grid-area's
    order), completed as CSS Grid 8.4 says; None where the grammar
    rejects value. Adi.CSS_Parser.Parse_Placement reads the same."""
    parts = value.split("/")
    if len(parts) > len(edges):
        return None
    lines = {e: (0, "", False) for e in edges}
    got = set()
    for edge, part in zip(edges, parts):
        line = parse_grid_line(part)
        if line is None:
            return None
        lines[edge] = line
        got.add(edge)

    def alone(line) -> bool:
        return bool(line[1]) and line[0] == 0 and not line[2]

    if ("Column_Start_Line" in edges and "Row_Start_Line" in edges
            and "Column_Start_Line" not in got and alone(lines["Row_Start_Line"])):
        lines["Column_Start_Line"] = lines["Row_Start_Line"]
    for start, end in (("Row_Start_Line", "Row_End_Line"),
                       ("Column_Start_Line", "Column_End_Line")):
        if end in edges and end not in got and start in edges and alone(lines[start]):
            lines[end] = lines[start]
    return lines


def _grid_line_ada(line: tuple[int, str, bool]) -> str:
    number, name, span = line
    if line == (0, "", False):
        return "Auto_Grid_Line"
    args = []
    if number != 0:
        args.append(f"Number => {number}")
    if name:
        args.append(f"Name => {ada_string_literal(name)}")
    if span:
        args.append("Span => True")
    return f"Grid_Line ({', '.join(args)})"


def _grid_lines_fields(lines: dict[str, tuple[int, str, bool]]) -> list[str]:
    """The composer steps naming each line, grid-area's parts."""
    return [f"Grid_Line ({edge}, {_grid_line_ada(lines[edge])})"
            for edge in GRID_LINE_EDGES if edge in lines]


def _line_names_ada(names: str) -> str:
    return f"Line_Names ({ada_string_literal(names)})" if names else "No_Line_Names"


GRID_AREAS_MAX_COLUMNS = 16  # Adi.Grid_Areas.Max_Columns
GRID_AREAS_MAX_ROWS = 32     # Adi.Grid_Areas.Max_Rows


def _grid_area_cells(row: str) -> Optional[list[str]]:
    """The cells of one template row, '.' for a null cell."""
    cells: list[str] = []
    i = 0
    while i < len(row):
        c = row[i]
        if c in " \t\n\r\f":
            i += 1
        elif c == ".":
            while i < len(row) and row[i] == ".":
                i += 1
            cells.append(".")
        elif re.match(r"[A-Za-z0-9_\-]", c) or ord(c) >= 128:
            start = i
            while i < len(row) and (re.match(r"[A-Za-z0-9_\-]", row[i]) or ord(row[i]) >= 128):
                i += 1
            if len(row[start:i].encode("utf-8")) > GRID_MAX_NAME_LENGTH:
                return None
            cells.append(row[start:i])
        else:
            return None
    return cells


def grid_areas_normal_form(value: str) -> Optional[str]:
    """grid-template-areas in its normal form, rows joined by '/' and
    cells by single spaces; None for a value that is not a valid
    template. Adi.Grid_Areas.Normal_Form reads the same grammar."""
    rows: list[str] = []
    i = 0
    while i < len(value):
        c = value[i]
        if c in " \t\n\r\f":
            i += 1
        elif c in "'\"":
            end = value.find(c, i + 1)
            if end < 0:
                return None
            rows.append(value[i + 1:end])
            i = end + 1
        else:
            return None
    if not 1 <= len(rows) <= GRID_AREAS_MAX_ROWS:
        return None
    grid: list[list[str]] = []
    for row in rows:
        cells = _grid_area_cells(row)
        if cells is None:
            return None
        if grid and len(cells) != len(grid[0]):
            return None
        if not 1 <= len(cells) <= GRID_AREAS_MAX_COLUMNS:
            return None
        grid.append(cells)
    names = {c for row in grid for c in row if c != "."}
    for name in names:
        spots = [(r, c) for r, row in enumerate(grid)
                 for c, cell in enumerate(row) if cell == name]
        r0 = min(r for r, _ in spots)
        r1 = max(r for r, _ in spots)
        c0 = min(c for _, c in spots)
        c1 = max(c for _, c in spots)
        if len(spots) != (r1 - r0 + 1) * (c1 - c0 + 1):
            return None
    return "/".join(" ".join(row) for row in grid)


def _is_grid_area_name(text: str) -> bool:
    return (bool(text) and not re.match(r"[0-9\-]", text[0])
            and all(re.match(r"[A-Za-z0-9_\-]", c) or ord(c) >= 128 for c in text)
            and text.lower() != "auto")


def parse_grid_area(value: str):
    """grid-area as ("name", name), or ("lines", [row, column, row span,
    column span]) with 0 for an auto line; None when it is neither."""
    v = value.strip()
    if _is_grid_area_name(v):
        return ("name", v)
    parts = [p.strip().lower() for p in v.split("/")]
    if len(parts) > 4:
        return None
    lines: list[tuple[int, bool]] = []
    for idx, part in enumerate(parts):
        m = re.match(r"^span[ \t\n\r]+([0-9]+)$", part)
        if idx == 3 and part == "-1":
            lines.append((GRID_SPAN_TO_END, True))
        elif part == "auto":
            lines.append((0, False))
        elif m and _ada_int(m.group(1)) > 0 and idx >= 2:
            lines.append((_ada_int(m.group(1)), True))
        elif re.match(r"^\+?[0-9]+$", part) and _ada_int(part) > 0:
            lines.append((_ada_int(part), False))
        else:
            return None

    def span_of(start: int, end_index: int) -> int:
        if end_index >= len(lines) or lines[end_index][0] == 0:
            return 1
        number, is_span = lines[end_index]
        if is_span:
            return number
        return number - start if start > 0 and number > start else 1

    row = lines[0][0]
    col = lines[1][0] if len(lines) > 1 else 0
    return ("lines", [row, col, span_of(row, 2), span_of(col, 3)])


#  Adi.CSS_Styles.Grid_Span_To_End: a column span reaching the last line.
GRID_SPAN_TO_END = 4096


def parse_grid_line_start(value: str):
    """grid-*-start as ("line", N), ("span", N) or ("auto", 0); None when
    it is none of them."""
    v = value.strip().lower()
    if v == "auto":
        return ("auto", 0)
    m = re.match(r"^span[ \t\n\r]+\+?([0-9]+)$", v)
    if m and _ada_int(m.group(1)) > 0:
        return ("span", _ada_int(m.group(1)))
    if re.match(r"^\+?[0-9]+$", v) and _ada_int(v) > 0:
        return ("line", _ada_int(v))
    return None


def parse_grid_line_end(value: str, column: bool) -> Optional[int]:
    """grid-*-end as the span it makes: span N, auto (1), or for a column
    -1, the last line. None for anything else."""
    v = value.strip().lower()
    if v == "auto":
        return 1
    m = re.match(r"^span[ \t\n\r]+\+?([0-9]+)$", v)
    if m and _ada_int(m.group(1)) > 0:
        return _ada_int(m.group(1))
    if column and v == "-1":
        return GRID_SPAN_TO_END
    return None


def parse_grid_placement(value: str, column: bool = False
                         ) -> tuple[Optional[int], Optional[int]]:
    """Parse grid-row / grid-column into (start, span). For a column an
    end line of -1 spans to the last line."""
    value = value.strip().lower()
    if not value or value == "auto":
        return (None, None)

    start: Optional[int] = None
    span: Optional[int] = None

    parts = [p.strip() for p in value.split("/", 1)]
    left = parts[0]
    right = parts[1] if len(parts) > 1 else None

    m_left_span = re.match(r'^span[ \t\n\r]+([0-9]+)$', left)
    if m_left_span:
        span = _ada_int(m_left_span.group(1))
    elif re.match(r'^[0-9]+$', left):
        start = _ada_int(left)

    if right:
        m_right_span = re.match(r'^span[ \t\n\r]+([0-9]+)$', right)
        if m_right_span:
            span = _ada_int(m_right_span.group(1))
        elif column and right == "-1" and start is not None:
            span = GRID_SPAN_TO_END
        elif re.match(r'^[0-9]+$', right) and start is not None:
            end_line = _ada_int(right)
            if end_line > start:
                span = end_line - start

    if start is not None and start <= 0:
        start = None
    if span is not None and span <= 0:
        span = None
    return (start, span)


def parse_color(value: str) -> Optional[ParsedColor]:
    """A CSS <color>, read as Adi.CSS_Color reads it (tools/css_color.py)."""
    parsed = css_color.parse(value, NAMED_COLORS)
    if parsed is None:
        return None
    if parsed[0] == "named":
        return ParsedColor(kind="named", name=parsed[1])
    if parsed[0] == "rgb":
        return ParsedColor(kind="rgb", r=parsed[1], g=parsed[2], b=parsed[3])
    return ParsedColor(kind="rgba", r=parsed[1], g=parsed[2], b=parsed[3], a=parsed[4])


PART_INTERACTION_PSEUDOS = {"hover", "hovered", "active", "pressed"}


def append_pseudo_state(
    pseudo_name: str,
    is_negated: bool,
    target_widget_states: list[WidgetState],
    target_widget_negated_states: list[WidgetState],
    target_part_states: list[WidgetState],
    target_part_negated_states: list[WidgetState],
    part_scope_enabled: bool,
) -> None:
    pseudo = pseudo_name.lower()
    if pseudo not in PSEUDO_CLASS_MAP:
        return

    state = PSEUDO_CLASS_MAP[pseudo]

    # :enabled is represented as not disabled.
    if state is None and pseudo == "enabled":
        state = WidgetState.DISABLED
        is_negated = not is_negated

    if state is None:
        return

    use_part_scope = part_scope_enabled and pseudo in PART_INTERACTION_PSEUDOS

    if use_part_scope:
        if is_negated:
            target_part_negated_states.append(state)
        else:
            target_part_states.append(state)
    else:
        if is_negated:
            target_widget_negated_states.append(state)
        else:
            target_widget_states.append(state)


def parse_pseudo_classes(
    pseudo_part: str,
    part_scope_enabled: bool,
    widget_states: list[WidgetState],
    widget_negated_states: list[WidgetState],
    part_states: list[WidgetState],
    part_negated_states: list[WidgetState],
) -> None:
    
    # Pattern to match :not(...) or :simple-pseudo
    pseudo_pattern = re.compile(r':not\s*\(\s*:?(\w+)\s*\)|:(\w+)')

    for match in pseudo_pattern.finditer(pseudo_part):
        if match.group(1):  # :not(...) matched
            append_pseudo_state(
                pseudo_name=match.group(1),
                is_negated=True,
                target_widget_states=widget_states,
                target_widget_negated_states=widget_negated_states,
                target_part_states=part_states,
                target_part_negated_states=part_negated_states,
                part_scope_enabled=part_scope_enabled,
            )
        elif match.group(2):  # :pseudo matched
            append_pseudo_state(
                pseudo_name=match.group(2),
                is_negated=False,
                target_widget_states=widget_states,
                target_widget_negated_states=widget_negated_states,
                target_part_states=part_states,
                target_part_negated_states=part_negated_states,
                part_scope_enabled=part_scope_enabled,
            )


#  Operators that match part of a value, or order it. The grammar is
#  equality and existence; Adi.CSS_Parser rejects the rest the same way.
ATTRIBUTE_OPERATOR_CHARS = "~|^$*<>!"

#  Both halves become an Ada identifier in the generated sheet, so both
#  are held to what one can be spelled from. Adi.CSS_Parser holds the
#  same shape, or a selector the runtime accepted would fail to compile.
ATTRIBUTE_NAME_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_-]*$")
ATTRIBUTE_VALUE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*$")


def take_property_conditions(
    selector_str: str,
    raw_selector: str,
) -> tuple[str, list[PropertyCondition], list[CssDiagnostic]]:
    """Strip [name] and [name="value"] off a selector, ahead of the colon split.

    Mirrors Take_Property_Conditions in src/adi-css_parser.adb, including
    which shapes are refused: the two pipelines resolve the same file and
    have to agree about what it means.
    """
    conditions: list[PropertyCondition] = []
    diagnostics: list[CssDiagnostic] = []
    remainder: list[str] = []
    i = 0
    n = len(selector_str)

    def refuse(message: str) -> tuple[str, list[PropertyCondition], list[CssDiagnostic]]:
        diagnostics.append(
            CssDiagnostic(
                code="attribute-syntax", message=message, selector=raw_selector
            )
        )
        return selector_str, [], diagnostics

    def bracket_end(open_at: int) -> int:
        """Index of the ']' closing the group at open_at, or -1."""
        j = open_at + 1
        quote = ""
        while j < n:
            if quote:
                if selector_str[j] == quote:
                    quote = ""
            elif selector_str[j] in "\"'":
                quote = selector_str[j]
            elif selector_str[j] == "]":
                return j
            j += 1
        return -1

    def negation_at(at: int) -> bool:
        """Whether a :not( opens here over a bracket group.

        Any other :not() is left for parse_pseudo_classes.
        """
        if selector_str[at:at + 5].lower() != ":not(":
            return False
        rest = selector_str[at + 5:].lstrip()
        return rest.startswith("[")

    def take_one(body: str, negated: bool) -> bool:
        eq = body.find("=")
        if eq < 0:
            name = body.strip().lower()
            if not ATTRIBUTE_NAME_RE.match(name):
                refuse(f"'{name}' is no widget property name in '{raw_selector}'")
                return False
            conditions.append(PropertyCondition(name=name, negated=negated))
            return True

        if eq > 0 and body[eq - 1] in ATTRIBUTE_OPERATOR_CHARS:
            refuse(f"Unsupported attribute operator in '[{body}]'")
            return False
        name = body[:eq].strip().lower()
        value = body[eq + 1:].strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        value = value.strip().lower()
        if not ATTRIBUTE_NAME_RE.match(name):
            refuse(f"'{name}' is no widget property name in '{raw_selector}'")
            return False
        if not ATTRIBUTE_VALUE_RE.match(value):
            refuse(f"'{value}' is no widget property value in '{raw_selector}'")
            return False
        conditions.append(
            PropertyCondition(name=name, value=value, negated=negated)
        )
        return True

    while i < n:
        negated = selector_str[i] != "[" and negation_at(i)
        if selector_str[i] != "[" and not negated:
            remainder.append(selector_str[i])
            i += 1
            continue

        open_at = selector_str.index("[", i) if negated else i
        close = bracket_end(open_at)
        if close < 0:
            return refuse(f"Unclosed attribute selector in '{raw_selector}'")

        stop = close
        if negated:
            stop = selector_str.find(")", close)
            if stop < 0:
                return refuse(f"Unclosed :not() in '{raw_selector}'")

        body = selector_str[open_at + 1:close].strip()
        if not body:
            return refuse(f"Empty attribute selector in '{raw_selector}'")

        if not take_one(body, negated):
            return selector_str, [], diagnostics

        i = stop + 1

    return "".join(remainder).strip(), conditions, diagnostics


def parse_selector_with_diagnostics(
    selector_str: str,
) -> tuple[Optional[ParsedSelector], list[CssDiagnostic]]:
    """Parse selectors like '.button:hover::label' and '.button::label:hover'."""
    diagnostics: list[CssDiagnostic] = []
    selector_str = selector_str.strip()
    raw_selector = selector_str

    selector_str, property_conditions, attr_diagnostics = take_property_conditions(
        selector_str, raw_selector
    )
    diagnostics.extend(attr_diagnostics)
    if attr_diagnostics:
        return None, diagnostics

    selector_type = "tag"
    if selector_str.startswith('.'):
        selector_type = "class"
        selector_str = selector_str[1:]
    elif selector_str.startswith('#'):
        selector_type = "id"
        selector_str = selector_str[1:]

    part_kind = "Main_Part"
    widget_pseudo_part = ""
    part_pseudo_part = ""
    part_scope_enabled = False

    if "::" in selector_str:
        left, right = selector_str.split("::", 1)
        left = left.strip()
        right = right.strip()

        left_first_colon = left.find(":")
        if left_first_colon == -1:
            name = left
        else:
            name = left[:left_first_colon].strip()
            widget_pseudo_part = left[left_first_colon:]

        right_first_colon = right.find(":")
        if right_first_colon == -1:
            part_name = right
        else:
            part_name = right[:right_first_colon]
            part_pseudo_part = right[right_first_colon:]

        part_key = part_name.strip().lower()
        if part_key not in SUPPORTED_PARTS:
            diagnostics.append(
                CssDiagnostic(
                    code="unsupported-part",
                    message=(
                        f"Unsupported part '{part_key}'. "
                        f"Supported: {', '.join(sorted(SUPPORTED_PARTS.keys()))}"
                    ),
                    selector=raw_selector,
                )
            )
            return None, diagnostics
        part_kind = SUPPORTED_PARTS[part_key]
        part_scope_enabled = part_kind != "Main_Part"
    else:
        first_colon = selector_str.find(":")
        if first_colon == -1:
            name = selector_str.strip()
        else:
            name = selector_str[:first_colon].strip()
            widget_pseudo_part = selector_str[first_colon:]

    if not name:
        #  Adi.CSS_Parser reports the same selector through Adi.Log, and
        #  names which of the shapes it is.
        diagnostics.append(
            CssDiagnostic(
                code="malformed-selector",
                message=(
                    f"Malformed selector '{raw_selector}'; a selector "
                    "wants a tag, class or id name"
                ),
                selector=raw_selector,
            )
        )
        return None, diagnostics

    widget_states: list[WidgetState] = []
    widget_negated_states: list[WidgetState] = []
    part_states: list[WidgetState] = []
    part_negated_states: list[WidgetState] = []

    # Pseudos before ::part are always widget-scoped.
    parse_pseudo_classes(
        pseudo_part=widget_pseudo_part,
        part_scope_enabled=False,
        widget_states=widget_states,
        widget_negated_states=widget_negated_states,
        part_states=part_states,
        part_negated_states=part_negated_states,
    )

    # Pseudos after ::part are part-scoped only for interactive states on non-main parts.
    parse_pseudo_classes(
        pseudo_part=part_pseudo_part,
        part_scope_enabled=part_scope_enabled,
        widget_states=widget_states,
        widget_negated_states=widget_negated_states,
        part_states=part_states,
        part_negated_states=part_negated_states,
    )

    return ParsedSelector(
        name=name,
        selector_type=selector_type,
        part_kind=part_kind,
        widget_states=widget_states,
        widget_negated_states=widget_negated_states,
        part_states=part_states,
        part_negated_states=part_negated_states,
        property_conditions=property_conditions,
    ), diagnostics


def parse_selector(selector_str: str) -> Optional[ParsedSelector]:
    selector, _ = parse_selector_with_diagnostics(selector_str)
    return selector


#  The <line-width> keywords (CSS Backgrounds 3 4.3), as
#  Adi.CSS_Styles.Thin_Width, Medium_Width and Thick_Width hold them.
LINE_WIDTH_KEYWORDS = {"thin": 1.0, "medium": 3.0, "thick": 5.0}


def parse_line_width(value: str) -> Optional[ParsedLength]:
    """A <line-width>: a length, or thin, medium or thick, as
    Adi.CSS_Parser's Parse_Line_Width reads it."""
    low = value.strip().lower()
    if low in LINE_WIDTH_KEYWORDS:
        return ParsedLength(LINE_WIDTH_KEYWORDS[low], "Px")
    return parse_length(value)


def parse_line_width_values(value: str) -> Optional[list[ParsedLength]]:
    """1-4 <line-width>s, for border-width."""
    parts = split_css_whitespace_tokens(value)
    widths = [parse_line_width(p) for p in parts]
    if not 1 <= len(widths) <= 4 or any(w is None for w in widths):
        return None
    return widths


#  The sizing properties' values (CSS Sizing 3 3.1-3.3), as
#  Adi.CSS_Parser's Parse_Size_Value reads them: auto is a preferred or
#  minimum size, none a maximum one, both held as Auto_Size.
SIZE_VALIDATORS = {"size": "preferred", "min-size": "minimum", "max-size": "maximum"}
SIZE_KEYWORDS = {
    "min-content": "Min_Content_Size",
    "max-content": "Max_Content_Size",
    "fit-content": "Fit_Content_Size",
}


def size_ada(value: str, kind: str) -> Optional[str]:
    """The Size_Value a sizing property's value names, as Ada; None
    where the property refuses it."""
    low = value.strip().lower()
    if low == ("none" if kind == "maximum" else "auto"):
        return "Auto_Size"
    if low in SIZE_KEYWORDS:
        return SIZE_KEYWORDS[low]
    length = parse_length(value)
    if length is None:
        return None
    return f"Size ({generate_length_ada(length)})"


def parse_box_values(value: str) -> Optional[list[ParsedLength]]:
    """Parse 1-4 length values for padding (no auto allowed)."""
    parts = split_css_whitespace_tokens(value)
    lengths = []

    for part in parts:
        length = parse_length(part)
        if length is None:
            return None
        lengths.append(length)

    if len(lengths) == 0:
        return None

    return lengths


# A margin token is either a ParsedLength or the string "auto".
MarginToken = Union[ParsedLength, str]


def parse_margin_box_values(value: str) -> Optional[list[MarginToken]]:
    """Parse 1-4 margin tokens; each token is a length or 'auto'."""
    parts = split_css_whitespace_tokens(value)
    tokens: list[MarginToken] = []

    for part in parts:
        if part.strip().lower() == "auto":
            tokens.append("auto")
        else:
            length = parse_length(part)
            if length is None:
                return None
            tokens.append(length)

    if not tokens:
        return None
    return tokens


@dataclass
class ParsedBoxShadow:
    offset_x: ParsedLength
    offset_y: ParsedLength
    blur_radius: ParsedLength
    spread_radius: ParsedLength
    color: ParsedColor


@dataclass
class ParsedTransition:
    duration_seconds: float
    easing: str
    property_set: str


@dataclass
class ParsedObjectPosition:
    kind: str  # "keyword" | "length"
    h_keyword: Optional[str] = None
    v_keyword: Optional[str] = None
    x_offset: Optional[ParsedLength] = None
    y_offset: Optional[ParsedLength] = None


def _split_selector_list(text: str) -> list[str]:
    """A selector list at its commas outside parentheses, brackets and
    quotes, so :is(p, table) and [title="a,b"] stay whole. Adi.CSS_Parser
    splits the same way."""
    parts: list[str] = []
    depth = 0
    quote = ""
    start = 0
    for i, c in enumerate(text):
        if quote:
            if c == quote:
                quote = ""
        elif c in "\"'":
            quote = c
        elif c in "([":
            depth += 1
        elif c in ")]" and depth > 0:
            depth -= 1
        elif c == "," and depth == 0:
            parts.append(text[start:i])
            start = i + 1
    parts.append(text[start:])
    return parts


def _first_list_item(value: str) -> str:
    """A comma-separated list's first item, commas in parentheses aside."""
    depth = 0
    for i, c in enumerate(value):
        if c == "(":
            depth += 1
        elif c == ")" and depth > 0:
            depth -= 1
        elif c == "," and depth == 0:
            return value[:i]
    return value


def parse_box_shadow(value: str) -> Optional[ParsedBoxShadow]:
    """Parse CSS box-shadow value like '2px 4px 10px rgba(0,0,0,0.25)'.
    One shadow is held: of a list, the first."""
    value = _first_list_item(value).strip().lower()

    if value == "none":
        return None

    # The colour is one token, before or after the lengths: the first
    # token that is a colour, as Adi.CSS_Parser takes it.
    # A negative blur is invalid, one from a calc() aside.
    color = None
    lengths = []
    for part in split_css_whitespace_tokens(value):
        if color is None:
            color = parse_color(part)
            if color is not None:
                continue
        length = parse_length(part)
        if length:
            if len(lengths) == 2 and is_negative_length(part):
                return None
            lengths.append(length)

    if len(lengths) < 2:
        return None

    offset_x = lengths[0]
    offset_y = lengths[1]
    blur_radius = lengths[2] if len(lengths) > 2 else ParsedLength(0.0, "Px")
    spread_radius = lengths[3] if len(lengths) > 3 else ParsedLength(0.0, "Px")

    if not color:
        color = ParsedColor(kind="rgba", r=0, g=0, b=0, a=0.25)

    return ParsedBoxShadow(
        offset_x=offset_x,
        offset_y=offset_y,
        blur_radius=blur_radius,
        spread_radius=spread_radius,
        color=color
    )


TRANSITION_EASING_MAP = {
    "linear": "Linear",
    "ease-in": "Ease_In",
    "ease-out": "Ease_Out",
    "ease-in-out": "Ease_In_Out",
    "ease": "Ease_In_Out",
}

TRANSITION_PROPERTY_MAP = {
    "all": "All_Properties",
    "color": "Props (Prop_Color)",
    "background-color": "Props (Prop_Background_Color)",
    "background": "Props (Prop_Background_Color)",
    "border-color": "Props (Prop_Border_Color)",
    "border-width": "Props (Prop_Border_Width)",
    "border-radius": "Props (Prop_Border_Radius)",
    "padding": "Props (Prop_Padding)",
    "margin": "Props (Prop_Margin)",
    "opacity": "Props (Prop_Opacity)",
    "box-shadow": "Props (Prop_Box_Shadow)",
    "font-size": "Props (Prop_Font_Size)",
}


def _inset_ada(token: str) -> Optional[str]:
    """One inset value as Ada: `auto` or a length."""
    if token.lower() == "auto":
        return "Auto_Inset"
    length = parse_length(token)
    return f"Inset ({generate_length_ada(length)})" if length else None


def parse_inset_shorthand(value: str) -> Optional[list[str]]:
    """`inset`: one to four values, top, right, bottom, left, as margin
    takes them (CSS Position 3, 3.1); the four sides as Ada, or None."""
    parts = split_css_whitespace_tokens(value)
    if not 1 <= len(parts) <= 4:
        return None
    sides = [_inset_ada(t) for t in parts]
    if any(s is None for s in sides):
        return None
    if len(sides) == 1:
        sides *= 4
    elif len(sides) == 2:
        sides += sides
    elif len(sides) == 3:
        sides.append(sides[1])
    return sides


def _transition_duration(token: str) -> Optional[float]:
    """Seconds if the token is a duration, else None.

    A property name can end in `s` -- border-radius does -- so a token only
    counts as a duration when what precedes the unit is a number. Treating
    the suffix alone as proof drops the whole declaration, which the runtime
    parser does not do.
    """
    for suffix, scale in (("ms", 0.001), ("s", 1.0)):
        if token.endswith(suffix) and len(token) > len(suffix):
            try:
                return float(token[: -len(suffix)]) * scale
            except ValueError:
                return None
    return None


def parse_transition(value: str) -> Optional[ParsedTransition]:
    """Parse a CSS transition, single or comma-separated.

    Transition_Spec holds one duration and one easing for the whole set, so
    a list cannot keep per-entry timings. The first entry supplies them and
    the properties are unioned, so listing several still animates all of
    them rather than only the first.
    """
    value = value.strip().lower()
    if not value or value == "none":
        return None

    #  The splitter drops empty entries, so a leading, trailing or doubled
    #  top-level comma would pass unnoticed. Count them instead.
    depth = 0
    commas = 0
    for ch in value:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(0, depth - 1)
        elif ch == "," and depth == 0:
            commas += 1

    entries = split_css_comma_tokens(value)
    if len(entries) != commas + 1:
        return None

    duration_seconds = None
    easing = "Ease_In_Out"
    named: list[str] = []

    for index, entry in enumerate(entries):
        entry = entry.strip()
        if not entry:
            continue
        property_name = "all"
        for token in re.split(r"\s+", entry):
            seconds = _transition_duration(token)
            if seconds is not None:
                if index == 0:
                    duration_seconds = seconds
            elif token in TRANSITION_EASING_MAP:
                if index == 0:
                    easing = TRANSITION_EASING_MAP[token]
            elif token in TRANSITION_PROPERTY_MAP:
                property_name = token
        if property_name not in named:
            named.append(property_name)

    #  Only the first entry's duration counts, so a list whose first entry
    #  has none is as invalid as a bare one.
    if duration_seconds is None:
        return None

    if "all" in named:
        property_set = "All_Properties"
    else:
        property_set = " + ".join(TRANSITION_PROPERTY_MAP[n] for n in named)

    return ParsedTransition(
        duration_seconds=duration_seconds,
        easing=easing,
        property_set=property_set,
    )


OBJECT_POSITION_KEYWORD_MAP = {
    "left": "Pos_Left",
    "center": "Pos_Center",
    "right": "Pos_Right",
    "top": "Pos_Top",
    "bottom": "Pos_Bottom",
}

OBJECT_POSITION_HORIZONTAL = {"left", "center", "right"}
OBJECT_POSITION_VERTICAL = {"top", "center", "bottom"}


def parse_object_position(value: str) -> Optional[ParsedObjectPosition]:
    """Parse a subset of object-position values.

    Supported:
    - center
    - keyword pairs (left/right/center + top/bottom/center, any order)
    - one/two length or percent offsets
    Rejected:
    - mixed keyword + length forms
    - advanced edge-offset syntax
    """
    tokens = split_css_whitespace_tokens(value.strip().lower())
    if not tokens:
        return None

    def keyword_position(token: str) -> Optional[ParsedObjectPosition]:
        if token in OBJECT_POSITION_HORIZONTAL:
            return ParsedObjectPosition(
                kind="keyword",
                h_keyword=OBJECT_POSITION_KEYWORD_MAP[token],
                v_keyword="Pos_Center",
            )
        if token in OBJECT_POSITION_VERTICAL:
            return ParsedObjectPosition(
                kind="keyword",
                h_keyword="Pos_Center",
                v_keyword=OBJECT_POSITION_KEYWORD_MAP[token],
            )
        return None

    if len(tokens) == 1:
        kw = keyword_position(tokens[0])
        if kw is not None:
            return kw
        x = parse_length(tokens[0])
        if x is not None:
            return ParsedObjectPosition(
                kind="length",
                x_offset=x,
                y_offset=ParsedLength(50.0, "Pct"),
            )
        return None

    if len(tokens) == 2:
        x = parse_length(tokens[0])
        y = parse_length(tokens[1])
        if x is not None and y is not None:
            return ParsedObjectPosition(
                kind="length",
                x_offset=x,
                y_offset=y,
            )

        h_keyword = None
        v_keyword = None
        for token in tokens:
            if token in {"left", "right"}:
                if h_keyword is not None:
                    return None
                h_keyword = OBJECT_POSITION_KEYWORD_MAP[token]
            elif token in {"top", "bottom"}:
                if v_keyword is not None:
                    return None
                v_keyword = OBJECT_POSITION_KEYWORD_MAP[token]
            elif token == "center":
                if h_keyword is None:
                    h_keyword = "Pos_Center"
                elif v_keyword is None:
                    v_keyword = "Pos_Center"
                else:
                    return None
            else:
                return None

        if h_keyword is None:
            h_keyword = "Pos_Center"
        if v_keyword is None:
            v_keyword = "Pos_Center"
        return ParsedObjectPosition(
            kind="keyword",
            h_keyword=h_keyword,
            v_keyword=v_keyword,
        )

    return None


def ada_string_literal(value: str) -> str:
    """Generate an Ada string literal with escaped quotes."""
    return '"' + value.replace('"', '""') + '"'


def parse_css_quoted_string(value: str) -> Optional[str]:
    """Parse a single/double quoted CSS string token."""
    v = value.strip()
    if len(v) < 2:
        return None
    if (v[0] == '"' and v[-1] == '"') or (v[0] == "'" and v[-1] == "'"):
        return v[1:-1]
    return None


#  Matches Adi.CSS_Styles.Max_CSS_Text_Length.
MAX_CSS_TEXT_LENGTH = 4096


def css_text_fits(text: str) -> bool:
    """Whether a style value can carry this text."""
    return len(text) <= MAX_CSS_TEXT_LENGTH


def parse_list_marker_string(value: str) -> Optional[str]:
    """Parse a quoted list-style-type marker a style value can carry."""
    marker = parse_css_quoted_string(value)
    if marker is None or not css_text_fits(marker):
        return None
    return marker


def parse_css_url_function(value: str) -> Optional[str]:
    """Parse url(...) and return unquoted URI content."""
    v = value.strip()
    if len(v) < 5:
        return None
    if not v.lower().startswith("url(") or not v.endswith(")"):
        return None
    inner = v[4:-1].strip()
    if not inner:
        return None
    quoted = parse_css_quoted_string(inner)
    uri = quoted if quoted is not None else inner
    return uri if css_text_fits(uri) else None


def _paint_color_ada(text: str) -> Optional[str]:
    """A <color> as Ada; `inherit` is a CSS-wide keyword, not a color."""
    color = parse_color(text)
    if color is None or (color.kind == "named" and color.name == "Inherit"):
        return None
    return generate_color_ada(color)


def parse_paint(value: str) -> Optional[str]:
    """The Paint_Id expression for a <paint> (SVG 2 §13.2), read as
    Adi.CSS_Parser's Parse_Paint reads it: none | <color> | <url>
    [none | <color>]? | context-fill | context-stroke."""
    v = value.strip()
    low = v.lower()
    if low == "none":
        return "No_Paint"
    if low == "context-fill":
        return "Context_Fill_Paint"
    if low == "context-stroke":
        return "Context_Stroke_Paint"
    if low.startswith("url(") and len(low) > 4:
        #  The url() ends at the first `)` outside a quoted string.
        close = None
        quote: Optional[str] = None
        i = 4
        while i < len(v):
            ch = v[i]
            if quote is not None:
                if ch == "\\":
                    i += 1
                elif ch == quote:
                    quote = None
            elif ch in ('"', "'"):
                quote = ch
            elif ch == ")":
                close = i
                break
            i += 1
        if close is None:
            return None
        uri = parse_css_url_function(v[:close + 1])
        if uri is None:
            return None
        ref = ada_string_literal(uri)
        rest = v[close + 1:].strip()
        if not rest:
            return f"Paint_URL ({ref})"
        if rest.lower() == "none":
            return f"Paint_URL ({ref}, Fallback_None)"
        color = _paint_color_ada(rest)
        if color is None:
            return None
        return f"Paint_URL ({ref}, Fallback_Color, {color})"
    color = _paint_color_ada(v)
    return f"Paint ({color})" if color is not None else None


def parse_alpha(value: str) -> Optional[float]:
    """An <alpha-value>, a number or a percentage, clamped to [0, 1]
    (SVG 2 §13.4.3)."""
    v = value.strip()
    percent = len(v) > 1 and v.endswith("%")
    if percent and v[-2].isspace():
        return None
    amount = parse_css_number(v[:-1]) if percent else number_value(v)
    if amount is None:
        return None
    return min(1.0, max(0.0, amount / 100.0 if percent else amount))


def parse_svg_length(value: str, non_negative: bool) -> Optional[ParsedLength]:
    """<length-percentage> | <number> (SVG 2 §13.5.3), a number in px.
    A calc() is left to the renderer."""
    number = number_value(value, 0.0 if non_negative else -math.inf)
    if number is not None:
        return ParsedLength(number, "Px")
    length = parse_length(value)
    if length is None:
        return None
    if non_negative and length.unit != "Calc" and length.amount < 0:
        return None
    return length


#  Matches Adi.CSS_Styles.Max_Dash_Array_Length.
MAX_DASH_ARRAY_LENGTH = 64


def parse_dasharray(value: str) -> Optional[list[ParsedLength]]:
    """none | [ [ <length-percentage> | <number> ]+ ]# (SVG 2 §13.5.6):
    the empty list for none, None where invalid -- a negative value, a
    comma not between two values, or more than MAX_DASH_ARRAY_LENGTH."""
    v = value.strip()
    if v.lower() == "none":
        return []
    values: list[ParsedLength] = []
    comma = False
    i = 0
    n = len(v)
    while i < n:
        ch = v[i]
        if ch in " \t\n\r":
            i += 1
        elif ch == ",":
            if not values or comma:
                return None
            comma = True
            i += 1
        else:
            start = i
            depth = 0
            while i < n and (depth > 0 or v[i] not in " \t\n\r,"):
                if v[i] == "(":
                    depth += 1
                elif v[i] == ")" and depth > 0:
                    depth -= 1
                i += 1
            if len(values) == MAX_DASH_ARRAY_LENGTH:
                return None
            length = parse_svg_length(v[start:i], non_negative=True)
            if length is None:
                return None
            values.append(length)
            comma = False
    if not values or comma:
        return None
    return values


def parse_miterlimit(value: str) -> Optional[float]:
    """A <number> of at least one (CSS Fill and Stroke 3 §4.2.5)."""
    return number_value(value, 1.0)


def split_css_whitespace_tokens(value: str) -> list[str]:
    """Split by whitespace outside quotes and parentheses."""
    tokens: list[str] = []
    current: list[str] = []
    quote: Optional[str] = None
    paren_depth = 0

    for ch in value:
        if quote is None:
            if ch in ('"', "'"):
                quote = ch
                current.append(ch)
            elif ch == '(':
                paren_depth += 1
                current.append(ch)
            elif ch == ')':
                if paren_depth > 0:
                    paren_depth -= 1
                current.append(ch)
            elif ch.isspace() and paren_depth == 0:
                if current:
                    tok = "".join(current).strip()
                    if tok:
                        tokens.append(tok)
                    current = []
            else:
                current.append(ch)
        else:
            current.append(ch)
            if ch == quote:
                quote = None

    if current:
        tok = "".join(current).strip()
        if tok:
            tokens.append(tok)

    return tokens


def parse_overflow_shorthand(value: str) -> Optional[tuple[str, str]]:
    """`overflow: <x> <y>?` as (overflow-x, overflow-y) Ada literals: one
    value is both axes (CSS Overflow 3, 3.1)."""
    parts = split_css_whitespace_tokens(value)
    if not 1 <= len(parts) <= 2:
        return None
    axes = [OVERFLOW_MAP.get(p.lower()) for p in parts]
    if any(a is None for a in axes):
        return None
    return (axes[0], axes[-1])

def split_css_comma_tokens(value: str) -> list[str]:
    """Split by commas at paren-depth 0 (preserves rgb(r,g,b) etc.)."""
    tokens: list[str] = []
    current: list[str] = []
    paren_depth = 0

    for ch in value:
        if ch == '(':
            paren_depth += 1
            current.append(ch)
        elif ch == ')':
            if paren_depth > 0:
                paren_depth -= 1
            current.append(ch)
        elif ch == ',' and paren_depth == 0:
            tok = "".join(current).strip()
            if tok:
                tokens.append(tok)
            current = []
        else:
            current.append(ch)

    if current:
        tok = "".join(current).strip()
        if tok:
            tokens.append(tok)

    return tokens


def parse_linear_gradient(value: str) -> Optional[ParsedLinearGradient]:
    """Parse a CSS linear-gradient() function value."""
    v = value.strip()
    low = v.lower()
    prefix = "linear-gradient("
    if not low.startswith(prefix) or not v.endswith(")"):
        return None

    inner = v[len(prefix):-1].strip()
    parts = split_css_comma_tokens(inner)
    if len(parts) < 2:
        return None

    angle = 180.0
    start = 0

    first = parts[0].strip()
    first_low = first.lower()

    DIRECTION_MAP = {
        "to top": 0.0,
        "to right": 90.0,
        "to bottom": 180.0,
        "to left": 270.0,
        "to top right": 45.0, "to right top": 45.0,
        "to bottom right": 135.0, "to right bottom": 135.0,
        "to bottom left": 225.0, "to left bottom": 225.0,
        "to top left": 315.0, "to left top": 315.0,
    }

    if first_low in DIRECTION_MAP:
        angle = DIRECTION_MAP[first_low]
        start = 1
    elif first_low.endswith("deg"):
        try:
            angle = float(first_low[:-3])
            start = 1
        except ValueError:
            pass
    elif first_low.endswith("grad"):
        try:
            angle = float(first_low[:-4]) * 360.0 / 400.0
            start = 1
        except ValueError:
            pass
    elif first_low.endswith("rad"):
        import math
        try:
            angle = float(first_low[:-3]) * 180.0 / math.pi
            start = 1
        except ValueError:
            pass
    elif first_low.endswith("turn"):
        try:
            angle = float(first_low[:-4]) * 360.0
            start = 1
        except ValueError:
            pass

    stop_parts = parts[start:]
    if len(stop_parts) < 2:
        return None

    stops: list[ParsedGradientStop] = []
    for tok in stop_parts:
        tok = tok.strip()
        # Try to split at the last space for an optional position suffix
        last_space = tok.rfind(' ')
        pos: Optional[float] = None
        color_str = tok
        if last_space > 0:
            pos_str = tok[last_space + 1:].strip()
            color_candidate = tok[:last_space].strip()
            if pos_str.endswith('%'):
                try:
                    pos = float(pos_str[:-1]) / 100.0
                    color_str = color_candidate
                except ValueError:
                    pass
        color = parse_color(color_str)
        if color is None:
            return None
        stops.append(ParsedGradientStop(color=color, position=pos))

    if len(stops) < 2:
        return None
    return ParsedLinearGradient(angle=angle, stops=stops)


def generate_gradient_ada(g: ParsedLinearGradient) -> str:
    """Generate Ada code for a Linear_Gradient Background_Image_Value."""
    MAX_STOPS = 16
    stops = g.stops[:MAX_STOPS]
    count = len(stops)

    # Build Gradient_Stop_Array literal (all 16 slots, unused ones padded)
    stop_exprs: list[str] = []
    for s in stops:
        color_ada = generate_color_ada(s.color)
        if s.position is not None:
            stop_exprs.append(
                f"Gradient_Stop_At ({color_ada}, {format_float(s.position)})")
        else:
            stop_exprs.append(f"Gradient_Stop_Auto ({color_ada})")
    # Pad remaining slots to Max_Gradient_Stops with the default stop value
    while len(stop_exprs) < MAX_STOPS:
        stop_exprs.append("Gradient_Stop_Auto (C (Black))")

    stops_ada = "[" + ", ".join(stop_exprs) + "]"
    angle_ada = format_float(g.angle)
    return (
        f"Linear_Gradient ({angle_ada}, {stops_ada}, {count})"
    )


def parse_list_style_shorthand(value: str) -> dict[str, str]:
    """Parse list-style shorthand into type/image/position components."""
    result: dict[str, str] = {}

    for tok in split_css_whitespace_tokens(value):
        low = tok.lower()
        if low in LIST_STYLE_POSITION_MAP:
            result["position"] = low
            continue

        if low == "none":
            if "type" not in result and "image" not in result:
                result["type"] = "none"
                result["image"] = "none"
            elif "type" not in result:
                result["type"] = "none"
            elif "image" not in result:
                result["image"] = "none"
            continue

        if parse_css_url_function(tok) is not None:
            result["image"] = tok
            continue

        if low in LIST_STYLE_TYPE_MAP or parse_list_marker_string(tok) is not None:
            result["type"] = tok

    return result


def parse_border_shorthand_components(
    value: str,
) -> tuple[Optional[ParsedLength], Optional[str], Optional[ParsedColor]]:
    """Parse a permissive border shorthand into (width, style, color)."""
    width: Optional[ParsedLength] = None
    style: Optional[str] = None
    color: Optional[ParsedColor] = None

    for tok in split_css_whitespace_tokens(value):
        low = tok.lower()
        if low in BORDER_STYLE_MAP:
            style = BORDER_STYLE_MAP[low]
            continue

        parsed_width = parse_line_width(tok)
        if parsed_width is not None:
            width = parsed_width
            continue

        parsed_color = parse_color(tok)
        if parsed_color is not None:
            color = parsed_color

    return width, style, color


def parse_flex_flow(value: str) -> Optional[tuple[str, str]]:
    """flex-flow as Ada's (direction, wrap): either or both, in either
    order, the one left out initial (CSS Flexbox 5.3); None when it is
    not one."""
    direction = wrap = None
    for word in value.lower().split():
        if direction is None and word in FLEX_DIRECTION_MAP:
            direction = FLEX_DIRECTION_MAP[word]
        elif wrap is None and word in FLEX_WRAP_MAP:
            wrap = FLEX_WRAP_MAP[word]
        else:
            return None
    if direction is None and wrap is None:
        return None
    return direction or "Row", wrap or "No_Wrap"


def parse_flex_shorthand(value: str):
    """flex as (grow, shrink, basis) with basis "auto", "content" or a
    parsed length; None when it is not one. Adi.CSS_Parser reads the same:
    none, auto, or grow [shrink] and a basis in either order; an omitted
    shrink is 1, an omitted basis 0 after a grow, and a basis alone grows
    and shrinks by 1."""
    low = value.strip().lower()
    if low == "none":
        return (0.0, 0.0, "auto")
    if low == "auto":
        return (1.0, 1.0, "auto")
    tokens = split_css_whitespace_tokens(value)
    if not 1 <= len(tokens) <= 3:
        return None
    grow, shrink, basis = 1.0, 1.0, None
    numbers = 0
    last_was_number = False
    for tok in tokens:
        after_number, last_was_number = last_was_number, False
        number = None
        if numbers == 0 or (numbers == 1 and after_number):
            number = number_value(tok, 0.0)
        if number is not None:
            if numbers == 0:
                grow = number
            else:
                shrink = number
            numbers += 1
            last_was_number = True
        elif basis is None and tok.lower() in ("auto", "content"):
            basis = tok.lower()
        elif basis is None and parse_length(tok) and not is_negative_length(tok):
            basis = parse_length(tok)
        else:
            return None
    if basis is None:
        if numbers == 0:
            return None
        basis = parse_length("0px")
    return (grow, shrink, basis)


#  Adi.CSS_Media.Apply_To_Widgets
MEDIA_MARK = "@adi-media"


def mark_media(css: str, diagnostics: list) -> tuple[str, list[str]]:
    """The sheet with each @media block outside any other replaced by its
    rules, a MEDIA_MARK statement before them naming the block's number
    and one after them naming 0; and the blocks' query lists. A :root rule
    or an at-rule in the block is dropped and reported."""
    out: list[str] = []
    queries: list[str] = []
    pos = 0
    n = len(css)
    while pos < n:
        stop = _item_end(css, pos, n - 1)
        if stop >= n or css[stop] != "{":
            out.append(css[pos:stop + 1])
            pos = stop + 1
            continue
        close = _block_close(css, stop, n - 1)
        m = re.match(r"\s*@media(?![\w-])", css[pos:stop], re.IGNORECASE)
        if m:
            queries.append(" ".join(css[pos + m.end():stop].split()))
            out.append(f"{MEDIA_MARK} {len(queries)};")
            out.append(_media_rules(css[stop + 1:close], diagnostics))
            out.append(f"{MEDIA_MARK} 0;")
        else:
            out.append(css[pos:close + 1])
        pos = close + 1
    return "".join(out), queries


def _media_rules(css: str, diagnostics: list) -> str:
    out: list[str] = []
    pos = 0
    n = len(css)
    while pos < n:
        stop = _item_end(css, pos, n - 1)
        block = stop < n and css[stop] == "{"
        end = _block_close(css, stop, n - 1) if block else stop
        head = css[pos:stop].strip()
        if head.startswith("@") or head == ":root":
            diagnostics.append(CssDiagnostic(
                code="unsupported-at-rule",
                message=f"'{head}' inside @media is outside a widget"
                        " stylesheet's grammar; it is dropped",
                selector=head))
        else:
            out.append(css[pos:end + 1])
        pos = end + 1
    return "".join(out)


def _drop_at_rules(css: str, diagnostics: list) -> str:
    """The sheet without its at-rules (@supports, @import, ...),
    each reported: outside a widget stylesheet's grammar, as
    Adi.CSS_Parser has it. A block goes with the blocks nested in it, a
    statement to its ';'."""
    out = []
    i = 0
    n = len(css)
    while i < n:
        #  Only where a rule could start: at the top level, between rules.
        j = i
        while j < n and css[j].isspace():
            j += 1
        if j < n and css.startswith(MEDIA_MARK, j):
            stop = css.index(";", j)
            out.append(css[i:stop + 1])
            i = stop + 1
            continue
        if j < n and css[j] == "@":
            brace = css.find("{", j)
            semi = css.find(";", j)
            if semi >= 0 and (brace < 0 or semi < brace):
                stop = semi
                head = css[j:semi]
            elif brace < 0:
                stop = n - 1
                head = css[j:]
            else:
                depth = 0
                stop = n - 1
                for k in range(brace, n):
                    if css[k] == "{":
                        depth += 1
                    elif css[k] == "}":
                        depth -= 1
                        if depth == 0:
                            stop = k
                            break
                head = css[j:brace]
            diagnostics.append(CssDiagnostic(
                code="unsupported-at-rule",
                message=f"'{head.strip()}' is outside a widget stylesheet's grammar;"
                        " it is dropped",
                selector=head.strip()))
            i = stop + 1
            continue
        #  A rule: copied through its closing brace.
        close = css.find("}", j)
        if close < 0:
            out.append(css[i:])
            break
        out.append(css[i:close + 1])
        i = close + 1
    return "".join(out)


#  font-size's keywords (CSS Fonts 4 2.5), as Adi.CSS_Parser's
#  Parse_Font_Size holds them: the absolute sizes as browsers have them
#  for a medium of 16px, and larger and smaller as 1.2 times the parent's
#  size or under it.
FONT_SIZE_KEYWORDS = {
    "xx-small": ("Px", 9.0),
    "x-small": ("Px", 10.0),
    "small": ("Px", 13.0),
    "medium": ("Px", 16.0),
    "large": ("Px", 18.0),
    "x-large": ("Px", 24.0),
    "xx-large": ("Px", 32.0),
    "xxx-large": ("Px", 48.0),
    "larger": ("Em", 6 / 5),
    "smaller": ("Em", 5 / 6),
}


def parse_font_size(value: str) -> Optional[ParsedLength]:
    """A <font-size>: a keyword or a length."""
    low = value.strip().lower()
    if low in FONT_SIZE_KEYWORDS:
        unit, amount = FONT_SIZE_KEYWORDS[low]
        return ParsedLength(f32(amount), unit)
    return parse_length(value)


def is_oblique_angle(value: str) -> bool:
    """An angle oblique takes: -90deg to 90deg (Is_Oblique_Angle)."""
    low = value.strip().lower()
    for unit, per in (("deg", 1.0), ("grad", 0.9), ("turn", 360.0),
                      ("rad", 180.0 / math.pi)):
        if low.endswith(unit):
            if unit == "rad" and low.endswith("grad"):
                continue
            number = parse_css_number(low[:-len(unit)])
            return number is not None and abs(number * per) <= 90.0
    return False


def parse_font_style(value: str) -> Optional[str]:
    low = value.strip().lower()
    if low in FONT_STYLE_MAP:
        return FONT_STYLE_MAP[low]
    parts = low.split(None, 1)
    if len(parts) == 2 and parts[0] == "oblique" and is_oblique_angle(parts[1]):
        return "Style_Oblique"
    return None


def parse_line_height_ada(value: str) -> Optional[str]:
    """A <line-height> as the Line_Height_Value it names."""
    low = value.strip().lower()
    if low == "normal":
        return "Normal_Line_Height"
    number = number_value(low, 0.0)
    if number is not None:
        return f"Line_Height ({format_float(number)})"
    length = parse_length(value)
    if length is not None:
        return f"Line_Height ({generate_length_ada(length)})"
    return None


SYSTEM_FONTS = {"caption", "icon", "menu", "message-box", "small-caption", "status-bar"}
FONT_WIDTH_KEYWORDS = {"ultra-condensed", "extra-condensed", "condensed", "semi-condensed",
                       "semi-expanded", "expanded", "extra-expanded", "ultra-expanded"}
#  Adi's names for the hundreds, which the shorthand does not take.
_ADI_WEIGHT_NAMES = {"thin", "extra-light", "ultralight", "light", "medium", "semi-bold",
                     "semibold", "extra-bold", "extrabold", "black"}


def parse_font_shorthand(value: str) -> Optional[list[str]]:
    """The composer steps font (CSS Fonts 4 2.8) names, as
    Adi.CSS_Parser's Read_Font_Shorthand reads it: [ style || small-caps
    || weight || width ]? size [ / line-height ]? family-list, or a
    system font keyword; a longhand omitted is cleared. None where it is
    no font value."""
    v = value.strip()
    low = v.lower()
    if low in SYSTEM_FONTS:
        return ['Font_Family ("system-ui")', "Clear (Prop_Font_Style)",
                "Clear (Prop_Font_Weight)", "Clear (Prop_Font_Size)",
                "Clear (Prop_Line_Height)"]
    tokens = []
    for m in re.finditer(r'(?:"[^"]*"?|\'[^\']*\'?|\([^)]*\)?|[^\s"\'(])+', v):
        tokens.append((m.start(), m.end(), m.group()))
    style = weight = None
    has_variant = has_width = False
    normals = 0
    i = 0
    while i < len(tokens):
        t = tokens[i][2].lower()
        if t == "normal":
            normals += 1
        elif t in ("italic", "oblique") and style is None:
            style = FONT_STYLE_MAP[t]
            if t == "oblique" and i + 1 < len(tokens) and is_oblique_angle(tokens[i + 1][2]):
                i += 1
        elif t == "small-caps" and not has_variant:
            has_variant = True
        elif t in FONT_WIDTH_KEYWORDS and not has_width:
            has_width = True
        elif weight is None and t in FONT_WEIGHT_MAP and t not in _ADI_WEIGHT_NAMES:
            weight = FONT_WEIGHT_MAP[t]
        else:
            break
        i += 1
        if normals + (style is not None) + has_variant + has_width + (weight is not None) > 4:
            return None
    if i >= len(tokens):
        return None
    start, end, text = tokens[i]
    slash = text.find("/")
    size = parse_font_size(text[:slash] if slash >= 0 else text)
    if size is None:
        return None
    pos = start + slash if slash >= 0 else end
    rest = v[pos:].lstrip()
    line_height = None
    if rest.startswith("/"):
        rest = rest[1:].lstrip()
        #  Up to white space outside parentheses.
        stop = next((k for k, c, depth in _scan(rest, 0, len(rest) - 1)
                     if depth == 0 and c in _CSS_SPACE), len(rest))
        line_height = parse_line_height_ada(rest[:stop])
        if line_height is None:
            return None
        rest = rest[stop:].lstrip()
    if not rest or not _validate_font_family(rest):
        return None
    return [f"Font_Style ({style})" if style else "Clear (Prop_Font_Style)",
            f"Font_Weight ({weight})" if weight else "Clear (Prop_Font_Weight)",
            f"Font_Size ({generate_length_ada(size)})",
            f"Line_Height ({line_height})" if line_height else "Clear (Prop_Line_Height)",
            f"Font_Family ({ada_string_literal(rest.strip())})"]


#  Adi.CSS_Parser's nesting limits, which this file mirrors.
MAX_RULE_NESTING = 16
MAX_NESTED_SELECTOR_LENGTH = 4096
MAX_NESTING_BYTES = 16 * 2 ** 20


def _past_literal(s: str, i: int, last: int) -> int:
    """Past the string, unquoted url() or escape at i of s, or i
    itself; never past last + 1 (Adi.CSS_Media.Literal_At)."""
    n = len(s)
    c = s[i]
    stop = i
    if c in "\"'":
        k = i + 1
        while k < n and s[k] not in (c, "\n", "\r", "\f"):
            if s[k] != "\\":
                k += 1
            elif s[k + 1:k + 3] == "\r\n":
                k += 3
            else:
                k += 2
        if k >= n:
            stop = n
        elif s[k] == c:
            stop = k + 1
        else:
            stop = k
    elif (c in "uU" and s[i:i + 4].lower() == "url("
          and (i == 0 or not re.match(r"[A-Za-z0-9_\-]|[^\x00-\x7f]", s[i - 1]))):
        k = i + 4
        while k < n and s[k] in " \t\n\r":
            k += 1
        if k < n and s[k] not in "\"')":
            while k < n and s[k] != ")":
                k += 2 if s[k] == "\\" else 1
            stop = n if k >= n else k + 1
    elif c == "\\":
        stop = min(i + 2, n)
    return min(stop, last + 1)


def _scan(s: str, first: int, last: int):
    """The positions of s[first .. last] outside literals, with the
    parentheses and brackets open before each."""
    i = first
    depth = 0
    while i <= last:
        past = _past_literal(s, i, last)
        if past > i:
            i = past
            continue
        c = s[i]
        yield i, c, depth
        if c in "([":
            depth += 1
        elif c in ")]":
            depth = max(0, depth - 1)
        i += 1


def _block_close(s: str, open_: int, last: int) -> int:
    depth = 0
    for i, c, _ in _scan(s, open_, last):
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return i
    return last + 1


def _item_end(s: str, first: int, last: int) -> int:
    for i, c, depth in _scan(s, first, last):
        if depth == 0 and c in ";{}":
            return i
    return last + 1


def _has_block(s: str, first: int, last: int) -> bool:
    return any(c == "{" for _, c, _ in _scan(s, first, last))


def _nested_selector_items(text: str) -> list[str]:
    items, start = [], 0
    for i, c, depth in _scan(text, 0, len(text) - 1):
        if depth == 0 and c == ",":
            items.append(text[start:i].strip())
            start = i + 1
    items.append(text[start:].strip())
    return [it for it in items if it]


def _replace_nesting(item: str, parent: str, elsewhere: str) -> Optional[str]:
    out, i = [], 0
    while i < len(item):
        past = _past_literal(item, i, len(item) - 1)
        if past > i:
            out.append(item[i:past])
            i = past
        elif item[i] == "&":
            if i == 0:
                out.append(parent)
            elif not elsewhere:
                return None
            else:
                out.append(elsewhere)
            i += 1
        else:
            out.append(item[i])
            i += 1
    return "".join(out)


def _nesting_selector_typed(item: str) -> bool:
    """Whether an "&" in item is followed by what would make a type
    selector of it, which CSS Nesting 1 refuses (Nesting_Selector_Typed)."""
    for i, c, _ in _scan(item, 0, len(item) - 1):
        if c == "&" and i + 1 < len(item):
            n = item[i + 1]
            if n.isascii() and (n.isalnum() or n in "-_*|\\") or not n.isascii():
                return True
    return False


def _has_nesting_selector(item: str) -> bool:
    return any(c == "&" for _, c, _ in _scan(item, 0, len(item) - 1))


def nested_widget_selector(parent: str, nested: str, diagnostics: list) -> Optional[str]:
    """A nested rule's selector list with its parent's written in, as
    Adi.CSS_Parser's Nested_Selector does for a widget sheet: each "&"
    replaced by each of the parent's selectors in turn; an item without
    "&", or with one the parent's type selector cannot stand at, left
    out and reported."""
    told = False

    def refused():
        if not told:
            diagnostics.append(CssDiagnostic(
                code="unsupported-selector",
                message=(f"The rule '{nested}' nested in '{parent}' cannot be read;"
                         " it is dropped with the rules in it"),
                selector=nested))
        return None

    if (len(parent) > MAX_NESTED_SELECTOR_LENGTH
            or len(nested) > MAX_NESTED_SELECTOR_LENGTH):
        return refused()
    parents = _nested_selector_items(parent)
    if not parents:
        return refused()
    out: list[str] = []
    for item in _nested_selector_items(nested):
        if len(", ".join(out)) > MAX_NESTED_SELECTOR_LENGTH:
            break
        if _nesting_selector_typed(item):
            told = True
            diagnostics.append(CssDiagnostic(
                code="unsupported-selector",
                message=(f"'&' in the nested selector '{item}' is followed by a type"
                         " selector, which must come first; it is dropped"),
                selector=item))
            continue
        if not _has_nesting_selector(item):
            told = True
            diagnostics.append(CssDiagnostic(
                code="unsupported-selector",
                message=(f"The nested selector '{item}' wants a combinator, which a"
                         " widget stylesheet's grammar has none of; it is dropped"),
                selector=item))
            continue
        for p in parents:
            typed = p[0] not in ".#:["
            one = _replace_nesting(item, p, "" if typed else p)
            if one is None:
                told = True
                diagnostics.append(CssDiagnostic(
                    code="unsupported-selector",
                    message=f"'{p}' cannot stand where '&' is in '{item}'; it is dropped",
                    selector=item))
            else:
                out.append(one)
    result = ", ".join(out)
    return result if 1 <= len(result) <= MAX_NESTED_SELECTOR_LENGTH else refused()


def flatten_nesting(css: str, diagnostics: list) -> str:
    """The sheet with every style rule nested in another written as a
    rule of its own, as Adi.CSS_Parser's Flatten_Nesting does for a
    widget sheet (CSS Nesting 1): a rule's declarations before its
    nested rules, those after a nested rule as a rule of their own; an
    at-rule nested in a rule, a rule past MAX_RULE_NESTING deep and one
    whose selector cannot be written dropped and reported."""
    out: list[str] = []
    state = {"added": 0, "exhausted": False}
    pos = 0
    n = len(css)

    def charge(count: int) -> bool:
        """Selector text written beyond the sheet's own, every copy
        counted against MAX_NESTING_BYTES; reported once past it."""
        if not state["exhausted"] and count <= MAX_NESTING_BYTES - state["added"]:
            state["added"] += count
            return True
        if not state["exhausted"]:
            state["exhausted"] = True
            diagnostics.append(CssDiagnostic(
                code="unsupported-selector",
                message=("Nested rules have written MAX_NESTING_BYTES of selectors;"
                         " the nested rules left, and the declarations after them,"
                         " are dropped"),
                selector=""))
        return False

    def flatten_rule(first: int, open_: int, close: int) -> None:
        stack = [{"sel": css[first:open_].strip(), "decls": [], "last": close - 1,
                  "close": close, "free": True, "wrote": False}]
        i = open_ + 1

        def flush(f):
            #  A rule with no declarations is still written, once, with
            #  an empty block: unnested, it would name its selector.
            text = "".join(f["decls"])
            if ((text.strip(" \t\n\r;") or not f["wrote"])
                    and (f["free"] or charge(len(f["sel"])))):
                f["free"] = False
                f["wrote"] = True
                out.append(f"{f['sel']} {{{text}}}\n")
            f["decls"] = []

        while stack:
            f = stack[-1]
            while i <= f["last"] and (css[i] in " \t\n\r" or css[i] == ";"):
                i += 1
            if i > f["last"]:
                flush(f)
                i = f["close"] + 1
                stack.pop()
            elif css[i] == "@":
                stop = _item_end(css, i, f["last"])
                if stop <= f["last"] and css[stop] == "{":
                    after = _block_close(css, stop, f["last"]) + 1
                elif stop <= f["last"] and css[stop] == ";":
                    after = stop + 1
                else:
                    after = stop
                head = css[i:stop].strip()
                diagnostics.append(CssDiagnostic(
                    code="unsupported-at-rule",
                    message=(f"'{head}' nested in a rule is outside a widget"
                             " stylesheet's grammar; it is dropped"),
                    selector=head))
                i = min(after, f["last"] + 1)
            else:
                stop = _item_end(css, i, f["last"])
                if stop > f["last"] or css[stop] != "{":
                    f["decls"].append(css[i:stop] + ";")
                    i = stop + 1
                else:
                    inner_close = _block_close(css, stop, f["last"])
                    prelude = css[i:stop].strip()
                    selector = None
                    if state["exhausted"]:
                        pass
                    elif len(stack) >= MAX_RULE_NESTING:
                        diagnostics.append(CssDiagnostic(
                            code="unsupported-selector",
                            message=(f"The rule '{prelude}' is nested past MAX_RULE_NESTING;"
                                     " it is dropped with the rules in it"),
                            selector=prelude))
                    else:
                        selector = nested_widget_selector(f["sel"], prelude, diagnostics)
                    if selector is None:
                        i = inner_close + 1
                    else:
                        flush(f)
                        i = stop + 1
                        stack.append({"sel": selector, "decls": [], "free": False,
                                      "wrote": False,
                                      "last": inner_close - 1, "close": inner_close})

    while pos < n:
        stop = _item_end(css, pos, n - 1)
        if stop >= n or css[stop] != "{":
            out.append(css[pos:stop + 1])
            pos = stop + 1
            continue
        close = _block_close(css, stop, n - 1)
        start = pos
        while start < stop and css[start] in " \t\n\r":
            start += 1
        if css[start] == "@" or close >= n or not _has_block(css, stop + 1, close - 1):
            out.append(css[pos:close + 1])
        else:
            out.append(css[pos:start])
            flatten_rule(start, stop, close)
        pos = close + 1
    return "".join(out)


#  Declarations only the HTML view lays out, which a widget stylesheet
#  refuses: Adi.CSS_Parser's Widget_Refused.
HTML_ONLY_VALUES = {"display": {"flow-root", "table", "inline-table", "table-caption", "contents"}}


def parse_text_decoration(value: str) -> Optional[tuple[str, bool]]:
    """text-decoration as Adi.CSS_Parser reads it: Ada's literal for its
    lines, and whether it names a style, a thickness or a color, which the
    HTML view alone paints. None for one it does not read."""
    lines = 0
    seen: set[str] = set()
    for token in split_css_whitespace_tokens(value.strip()):
        low = token.lower()
        if low in TEXT_DECORATION_LINES or low in ("none", "blink"):
            kind = low
            lines += TEXT_DECORATION_LINES.get(low, 0)
        elif low in ("solid", "double", "dotted", "dashed", "wavy"):
            kind = "style"
        elif low in ("auto", "from-font") or parse_length(token):
            kind = "thickness"
        elif low != "inherit" and parse_color(token):
            kind = "color"
        else:
            return None
        if kind in seen:
            return None
        seen.add(kind)
    if not seen or ("none" in seen and seen & {*TEXT_DECORATION_LINES, "blink"}):
        return None
    return TEXT_DECORATION_SETS[lines], bool(seen & {"style", "thickness", "color"})


def is_html_only(name: str, value: str) -> bool:
    return (name.lower() in HTML_ONLY_PROPERTIES
            or value.strip().lower() in HTML_ONLY_VALUES.get(name.lower(), set())
            or (name.lower() == "text-decoration"
                and (parse_text_decoration(value) or ("", False))[1]))


def strip_important(value: str) -> str:
    """A value without its "!important": a widget sheet reads the
    declaration and has no use for its importance, as Adi.CSS_Parser."""
    m = re.search(r"!\s*important\s*$", value, re.IGNORECASE)
    return value[:m.start()].strip() if m else value


#  box-sizing in a widget sheet, as Adi.CSS_Parser reads it. A widget's
#  box is its border box: border-box is taken without a diagnostic and
#  sets nothing; content-box and the keywords that come to it or to the
#  parent's are refused; any other value is invalid.
WIDGET_BOX_SIZING_REFUSED = frozenset({"content-box", "initial", "unset", "inherit"})


def is_widget_border_box(name: str, value: str) -> bool:
    """Whether name: value, importance aside, is box-sizing: border-box."""
    return (name.strip().lower() == "box-sizing"
            and strip_important(value).strip().lower() == "border-box")


def widget_box_sizing_diagnostic(value: str, selector: str) -> CssDiagnostic:
    """The diagnostic for a widget sheet's box-sizing other than border-box."""
    if value.strip().lower() in WIDGET_BOX_SIZING_REFUSED:
        return CssDiagnostic(
            code="html-view-only",
            message=(f"'box-sizing: {value}': a widget's box is its border box,"
                     " so a widget stylesheet takes border-box alone and drops"
                     " the declaration"),
            selector=selector,
            property_name="box-sizing",
            property_value=value,
        )
    return CssDiagnostic(
        code="invalid-property-value",
        message="Invalid value for 'box-sizing'",
        selector=selector,
        property_name="box-sizing",
        property_value=value,
    )


def set_css_property(properties: dict[str, str], name: str, value: str) -> None:
    """Set/override a CSS property while preserving declaration order semantics."""
    value = strip_important(value)
    # Python dict updates keep the original key position. For CSS cascade semantics
    # (especially shorthand/longhand interactions), move existing keys to the end
    # when overridden so later declarations are emitted later.
    if name in properties:
        del properties[name]
    properties[name] = value


def take_declaration(properties: dict[str, str], name: str, value: str) -> bool:
    """Set a declaration and say whether its value is valid. An invalid one
    leaves an earlier one standing, except where a var() is unresolved."""
    valid = validate_property_value(name, value)
    if valid or "var(" in value:
        set_css_property(properties, canonical_property_name(name), value)
    return valid


def merge_css_properties(target: dict[str, str], source: dict[str, str]) -> None:
    """Merge properties into target, preserving source declaration order."""
    for prop_name, prop_value in source.items():
        set_css_property(target, prop_name, prop_value)


def _is_float(value: str) -> bool:
    return parse_css_number(value) is not None


def _validate_border_or_outline_shorthand(
    value: str,
    style_map: dict[str, str],
) -> bool:
    tokens = split_css_whitespace_tokens(value)
    if not tokens:
        return False

    any_valid = False
    for token in tokens:
        if token.lower() in style_map:
            any_valid = True
            continue
        if parse_line_width(token) is not None:
            any_valid = True
            continue
        if parse_color(token) is not None:
            any_valid = True
            continue
        return False
    return any_valid


def _validate_list_style_shorthand(value: str) -> bool:
    tokens = split_css_whitespace_tokens(value)
    if not tokens:
        return False

    any_valid = False
    for token in tokens:
        low = token.lower()
        if low in LIST_STYLE_POSITION_MAP:
            any_valid = True
            continue
        if low == "none":
            any_valid = True
            continue
        if parse_css_url_function(token) is not None:
            any_valid = True
            continue
        if low in LIST_STYLE_TYPE_MAP or parse_list_marker_string(token) is not None:
            any_valid = True
            continue
        return False
    return any_valid


CSS_WHITESPACE = " \t\n\r\f"


def split_declarations(body: str) -> list[tuple[str, str]]:
    """The (name, value) declarations of a block, each ended by a ';'
    outside strings, parentheses and brackets, as in content: ";" or
    url(data:...;base64,...); a string left open ends with its line."""
    pieces: list[str] = []
    depth = 0
    quote = ""
    start = 0
    i = 0
    while i < len(body):
        c = body[i]
        if c == "\\":
            # An escape: a hex one with the space that may end it, a line
            # break, or one character.
            hexdigits = 0
            while hexdigits < 6 and i + 1 < len(body) and body[i + 1] in "0123456789abcdefABCDEF":
                i += 1
                hexdigits += 1
            if body[i + 1:i + 3] == "\r\n":
                i += 2
            elif hexdigits > 0 and i + 1 < len(body) and body[i + 1] in " \t\n\r\f":
                i += 1
            elif hexdigits == 0:
                i += 1
        elif quote:
            # A string left open ends with its line, as CSS reads it.
            if c == quote or c in "\n\r":
                quote = ""
        elif c in "\"'":
            quote = c
        elif c in "([":
            depth += 1
        elif c in ")]" and depth > 0:
            depth -= 1
        elif c == ";" and depth == 0:
            pieces.append(body[start:i])
            start = i + 1
        i += 1
    pieces.append(body[start:])
    result = []
    for piece in pieces:
        m = re.match(r'\s*([\w-]+)\s*:\s*(.*?)\s*$', piece, re.DOTALL)
        if m:
            result.append((m.group(1), m.group(2)))
    return result


def _is_ident_start(ch: str) -> bool:
    return (
        "a" <= ch <= "z" or "A" <= ch <= "Z" or ch == "_" or ord(ch) >= 0x80
    )


def _is_ident_char(ch: str) -> bool:
    return _is_ident_start(ch) or "0" <= ch <= "9" or ch == "-"


def _is_css_ident(token: str) -> bool:
    """A CSS identifier: -apple-system and a name in its own script both are."""
    if not token:
        return False
    if token[0] == "-":
        if len(token) < 2 or not (
            _is_ident_start(token[1]) or token[1] == "-"
        ):
            return False
    elif not _is_ident_start(token[0]):
        return False
    return all(_is_ident_char(ch) for ch in token)


def _validate_font_family(value: str) -> bool:
    """A CSS font-family value: <family-name>#.

    A quoted name is a string; an unquoted one is a sequence of
    identifiers, so a word opening with a digit wants quoting -- CSS
    Fonts spells that example "Hawaii 5-0". Adi.CSS_Parser's
    Is_Font_Family_List holds this same grammar.
    """
    raw = value.strip(CSS_WHITESPACE)
    if not raw or not css_text_fits(raw):
        return False
    # Split on commas that are not inside quotes
    names: list[str] = []
    current: list[str] = []
    in_quote: str | None = None
    for ch in raw:
        if in_quote:
            current.append(ch)
            if ch == in_quote:
                in_quote = None
        elif ch in ('"', "'"):
            in_quote = ch
            current.append(ch)
        elif ch == ',':
            names.append(''.join(current).strip(CSS_WHITESPACE))
            current = []
        else:
            current.append(ch)
    names.append(''.join(current).strip(CSS_WHITESPACE))

    for name in names:
        if not name:
            return False
        if name[0] in ('"', "'"):
            #  The quote stands at the ends and nowhere between them.
            if (len(name) < 2 or name[-1] != name[0]
                    or name[0] in name[1:-1]):
                return False
            continue
        #  Split on CSS white space alone: str.split() would also break
        #  on a no-break space, which CSS counts as a character of the
        #  name, and would join across a vertical tab, which it does not.
        tokens = [t for t in re.split(f"[{CSS_WHITESPACE}]+", name) if t]
        if not tokens or not all(_is_css_ident(t) for t in tokens):
            return False
    return True


def validate_property_value(property_name: str, value: str) -> bool:
    validator = property_validator(property_name)
    if validator is None:
        return False

    #  The CSS-wide keywords answer for every property, ahead of the
    #  grammars below.  `initial`, and `unset` on a property that does
    #  not inherit, are the whole-property clear; `inherit`, and `unset`
    #  on one that does, want a value from a cascade Adi has none of.
    if css_wide_keyword(property_name, value) is not None:
        return clears_to_initial(property_name, value)

    #  The slash is font's, between size and line height.
    if property_name in NON_NEGATIVE_PROPERTIES and any(
            is_negative_length(t)
            for t in split_css_whitespace_tokens(value.replace("/", " "))):
        return False

    low = value.strip().lower()

    if validator == "color":
        return parse_color(value) is not None
    if validator == "url-or-none":
        return low == "none" or parse_css_url_function(value) is not None
    if validator == "url-or-gradient-or-none":
        return (low == "none"
                or parse_css_url_function(value) is not None
                or parse_linear_gradient(value) is not None)
    if validator == "length":
        return parse_length(value) is not None
    if validator == "inset":
        return low == "auto" or parse_length(value) is not None
    if validator == "inset-1-4":
        return parse_inset_shorthand(value) is not None
    if validator == "line-width":
        return parse_line_width(value) is not None
    if validator == "line-width-1-4":
        return parse_line_width_values(value) is not None
    if validator == "box-1-4-length":
        lengths = parse_box_values(value)
        return lengths is not None and 1 <= len(lengths) <= 4
    if validator == "margin-side":
        return low == "auto" or parse_length(value) is not None
    if validator == "margin-pair":
        parts = split_css_whitespace_tokens(value)
        return (1 <= len(parts) <= 2
                and all(_parse_margin_token(t) is not None for t in parts))
    if validator == "length-pair":
        parts = split_css_whitespace_tokens(value)
        return 1 <= len(parts) <= 2 and all(parse_length(t) for t in parts)
    if validator == "box-1-4-margin":
        tokens = parse_margin_box_values(value)
        return tokens is not None and 1 <= len(tokens) <= 4
    if validator == "border-style":
        return low in BORDER_STYLE_MAP
    if validator == "border-shorthand":
        return _validate_border_or_outline_shorthand(value, BORDER_STYLE_MAP)
    if validator in SIZE_VALIDATORS:
        return size_ada(value, SIZE_VALIDATORS[validator]) is not None
    if validator == "font-family":
        return _validate_font_family(value)
    if validator == "font-weight":
        return low in FONT_WEIGHT_MAP
    if validator == "font-style":
        return parse_font_style(value) is not None
    if validator == "font-size":
        return parse_font_size(value) is not None
    if validator == "font-shorthand":
        return parse_font_shorthand(value) is not None
    if validator == "text-align":
        return low in TEXT_ALIGN_MAP
    if validator == "vertical-align":
        return low in VERTICAL_ALIGN_MAP
    if validator == "text-decoration":
        #  A widget's is its lines; is_html_only has the rest.
        return (parse_text_decoration(value) or ("", True))[1] is False
    if validator == "white-space":
        return low in WHITE_SPACE_MAP
    if validator == "direction":
        return low in DIRECTION_MAP
    if validator == "unicode-bidi":
        return low in UNICODE_BIDI_MAP
    if validator == "text-overflow":
        return low in TEXT_OVERFLOW_MAP
    if validator == "text-wrap-mode":
        return low in TEXT_WRAP_MODE_MAP
    if validator == "line-height":
        return parse_line_height_ada(value) is not None
    if validator == "object-fit":
        return low in OBJECT_FIT_MAP
    if validator == "object-position":
        return parse_object_position(value) is not None
    if validator == "list-style-type":
        return low in LIST_STYLE_TYPE_MAP or parse_list_marker_string(value) is not None
    if validator == "list-style-position":
        return low in LIST_STYLE_POSITION_MAP
    if validator == "list-style-shorthand":
        return _validate_list_style_shorthand(value)
    if validator == "number":
        return number_value(value) is not None
    if validator == "number-non-negative":
        return number_value(value, 0.0) is not None
    if validator == "int":
        return integer_value(value) is not None
    if validator == "overflow":
        return low in OVERFLOW_MAP
    if validator == "overflow-shorthand":
        return parse_overflow_shorthand(value) is not None
    if validator == "cursor":
        return low in CURSOR_MAP
    if validator == "visibility":
        return low in VISIBILITY_MAP
    if validator == "display":
        return low in DISPLAY_MAP
    if validator == "position":
        return low in POSITION_MAP
    if validator == "flex-direction":
        return low in FLEX_DIRECTION_MAP
    if validator == "flex-wrap":
        return low in FLEX_WRAP_MAP
    if validator == "flex-flow":
        return parse_flex_flow(value) is not None
    if validator == "justify-content":
        return align_value(JUSTIFY_CONTENT_MAP, value, False) is not None
    if validator == "align-items":
        return align_value(ALIGN_ITEMS_MAP, value, True) is not None
    if validator == "align-self":
        return align_value(ALIGN_SELF_MAP, value, True) is not None
    if validator in ("justify-items", "justify-self"):
        return parse_justify(value, validator == "justify-items") is not None
    if validator in ("place-content", "place-items", "place-self"):
        return parse_place(validator, value) is not None
    if validator == "align-content":
        return align_value(ALIGN_CONTENT_MAP, value, False) is not None
    if validator == "gap":
        lengths = parse_box_values(value)
        return lengths is not None and len(lengths) >= 1
    if validator == "flex-basis":
        return low in {"auto", "content"} or parse_length(value) is not None
    if validator == "grid-tracks":
        return parse_grid_track_property(property_name, value) is not None
    if validator == "grid-template-areas":
        normal = grid_areas_normal_form(value)
        return low == "none" or (normal is not None and css_text_fits(normal))
    if validator == "grid-area":
        return parse_grid_placement_lines(value, GRID_LINE_EDGES) is not None
    if validator == "flex":
        return parse_flex_shorthand(value) is not None
    if validator in ("grid-line-start", "grid-column-end", "grid-row-end"):
        return parse_grid_line(value) is not None
    if validator == "grid-placement":
        return parse_grid_placement_lines(
            value, ("Column_Start_Line", "Column_End_Line")) is not None
    if validator == "box-shadow":
        return (_first_list_item(low).strip() == "none"
                or parse_box_shadow(value) is not None)
    if validator == "outline-style":
        return low in OUTLINE_STYLE_MAP
    if validator == "outline-shorthand":
        return _validate_border_or_outline_shorthand(value, OUTLINE_STYLE_MAP)
    if validator == "transition":
        return low == "none" or parse_transition(value) is not None
    if validator == "paint":
        return parse_paint(value) is not None
    if validator == "alpha":
        return parse_alpha(value) is not None
    if validator == "svg-length":
        return parse_svg_length(value, non_negative=False) is not None
    if validator == "svg-length-non-negative":
        return parse_svg_length(value, non_negative=True) is not None
    if validator == "dasharray":
        return parse_dasharray(value) is not None
    if validator == "miterlimit":
        return parse_miterlimit(value) is not None
    if validator == "fill-rule":
        return low in FILL_RULE_MAP
    if validator == "stroke-linecap":
        return low in STROKE_LINECAP_MAP
    if validator == "stroke-linejoin":
        return low in STROKE_LINEJOIN_MAP
    return False


# ── Custom Property Preprocessing ─────────────────────────────────────────


def collect_at_property_blocks(
    css_content: str,
) -> tuple[dict[str, str], str]:
    """Extract @property --name { initial-value: ... } blocks.

    Returns (defaults dict, cleaned CSS with @property blocks removed).
    """
    defaults: dict[str, str] = {}
    # Match @property --name { ... } — balanced braces, non-greedy
    pattern = re.compile(
        r'@property\s+(--[\w-]+)\s*\{([^}]*)\}', re.DOTALL
    )
    for m in pattern.finditer(css_content):
        var_name = m.group(1)
        body = m.group(2)
        iv_match = re.search(
            r'initial-value\s*:\s*([^;]+);?', body
        )
        if iv_match:
            defaults[var_name] = iv_match.group(1).strip()
    cleaned = pattern.sub('', css_content)
    return defaults, cleaned


def collect_root_variables(
    css_content: str,
    defaults: dict[str, str],
) -> tuple[dict[str, str], list[tuple[str, str]], str, list[CssDiagnostic]]:
    """Extract :root { ... } blocks.

    Collect root-scoped custom properties, and the normal root
    declarations in order, each as written, importance and all.
    Returns (variables, root_declarations, cleaned_css, diagnostics).
    """
    variables = dict(defaults)
    root_properties: list[tuple[str, str]] = []
    diagnostics: list[CssDiagnostic] = []

    root_pattern = re.compile(r':root\s*\{([^}]*)\}', re.DOTALL)
    for m in root_pattern.finditer(css_content):
        body = m.group(1)
        for prop_name, prop_value in split_declarations(body):
            if prop_name.startswith('--'):
                variables[prop_name] = prop_value
            else:
                root_properties.append((prop_name.lower(), prop_value))
    cleaned = root_pattern.sub('', css_content)
    return variables, root_properties, cleaned, diagnostics


def strip_non_root_custom_properties(
    css_content: str,
) -> tuple[str, list[CssDiagnostic]]:
    """Remove --name: value declarations from non-:root blocks.

    Returns (cleaned CSS, diagnostics).
    """
    diagnostics: list[CssDiagnostic] = []
    custom_prop_pattern = re.compile(r'--[\w-]+\s*:[^;]*;?')

    def process_block(m: re.Match) -> str:
        selector = m.group(1).strip()
        body = m.group(2)
        # :root blocks are already removed; this handles leftovers
        if selector == ':root':
            return m.group(0)
        new_body = body
        for decl in custom_prop_pattern.finditer(body):
            decl_text = decl.group(0)
            prop_name = decl_text.split(':')[0].strip()
            diagnostics.append(CssDiagnostic(
                code="non-root-custom-property-ignored",
                message=(
                    f"Custom property '{prop_name}' outside :root is "
                    f"ignored; only :root custom properties are supported"
                ),
                selector=selector,
                property_name=prop_name,
            ))
            new_body = new_body.replace(decl_text, '', 1)
        return f"{m.group(1)}{{{new_body}}}"

    block_pattern = re.compile(r'([^{}]+)\{([^{}]*)\}', re.DOTALL)
    cleaned = block_pattern.sub(process_block, css_content)
    return cleaned, diagnostics


def _find_var_end(text: str, start: int) -> int:
    """Find the closing paren of var(...) starting after 'var('.

    Returns index of the closing ')' or -1 if unbalanced.
    """
    depth = 1
    i = start
    while i < len(text):
        if text[i] == '(':
            depth += 1
        elif text[i] == ')':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def resolve_var_references(
    css_content: str,
    variables: dict[str, str],
    max_depth: int = 10,
) -> tuple[str, list[CssDiagnostic]]:
    """Resolve var(--name) and var(--name, fallback) references.

    Handles nested var() and nested parentheses in fallback values.
    Returns (resolved CSS, diagnostics).
    """
    diagnostics: list[CssDiagnostic] = []

    def _is_var_boundary(text: str, pos: int) -> bool:
        """Check that 'var(' at pos is not part of another identifier."""
        if pos == 0:
            return True
        prev = text[pos - 1]
        return not (prev.isalnum() or prev in '_-')

    def resolve_once(text: str) -> tuple[str, bool]:
        """Single pass of var() resolution. Returns (result, changed)."""
        result = []
        i = 0
        changed = False
        while i < len(text):
            if text[i:i+4] == 'var(' and _is_var_boundary(text, i):
                end = _find_var_end(text, i + 4)
                if end == -1:
                    result.append(text[i:])
                    break
                inner = text[i+4:end]
                # Split into name and fallback at the first comma that
                # is not inside nested parens
                comma_pos = None
                depth = 0
                for j, c in enumerate(inner):
                    if c == '(':
                        depth += 1
                    elif c == ')':
                        depth -= 1
                    elif c == ',' and depth == 0:
                        comma_pos = j
                        break
                if comma_pos is not None:
                    var_name = inner[:comma_pos].strip()
                    fallback = inner[comma_pos+1:].strip()
                else:
                    var_name = inner.strip()
                    fallback = None

                if var_name in variables:
                    result.append(variables[var_name])
                    changed = True
                elif fallback is not None:
                    result.append(fallback)
                    changed = True
                else:
                    # Keep original text; diagnostics emitted in final scan
                    result.append(text[i:end+1])
                i = end + 1
            else:
                result.append(text[i])
                i += 1
        return ''.join(result), changed

    for iteration in range(max_depth):
        css_content, changed = resolve_once(css_content)
        if not changed:
            break
    else:
        # Reached max depth — check if there are still unresolved var()
        if 'var(' in css_content:
            diagnostics.append(CssDiagnostic(
                code="var-resolution-depth-exceeded",
                message=(
                    f"var() resolution exceeded max depth ({max_depth}); "
                    f"possible cycle or deeply nested references"
                ),
            ))

    # Emit diagnostics once for any remaining unresolved var() references
    i = 0
    while i < len(css_content):
        if css_content[i:i+4] == 'var(' and _is_var_boundary(css_content, i):
            end = _find_var_end(css_content, i + 4)
            if end == -1:
                break
            inner = css_content[i+4:end]
            # Find comma outside parens
            comma_pos = None
            depth = 0
            for j, c in enumerate(inner):
                if c == '(':
                    depth += 1
                elif c == ')':
                    depth -= 1
                elif c == ',' and depth == 0:
                    comma_pos = j
                    break
            var_name = (inner[:comma_pos].strip() if comma_pos is not None
                        else inner.strip())
            diagnostics.append(CssDiagnostic(
                code="unresolved-variable",
                message=f"Unresolved CSS variable '{var_name}'",
                property_name=var_name,
            ))
            i = end + 1
        else:
            i += 1

    return css_content, diagnostics


def resolve_variable_map(
    variables: dict[str, str],
    max_depth: int = 10,
) -> tuple[dict[str, str], list[CssDiagnostic]]:
    """Resolve nested var() references inside the variable map itself."""
    diagnostics: list[CssDiagnostic] = []
    resolved: dict[str, str] = {}
    for name, value in variables.items():
        final_value, diags = resolve_var_references(value, variables, max_depth=max_depth)
        resolved[name] = final_value
        diagnostics.extend(diags)
    return resolved, diagnostics


def preprocess_custom_properties_with_metadata(
    css_content: str,
) -> tuple[str, dict[str, str], list[tuple[str, str]], list[CssDiagnostic]]:
    """Full custom-property preprocessing pipeline.

    1. Collect @property defaults
    2. Collect :root custom properties
    3. Collect :root normal properties
    3. Strip non-root custom properties
    4. Resolve var() references

    Returns (preprocessed CSS, resolved_variables, resolved root
    declarations in order, diagnostics).
    """
    all_diagnostics: list[CssDiagnostic] = []

    defaults, css_content = collect_at_property_blocks(css_content)
    variables, root_properties, css_content, diags = collect_root_variables(css_content, defaults)
    all_diagnostics.extend(diags)

    variables, diags = resolve_variable_map(variables)
    all_diagnostics.extend(diags)

    css_content, diags = strip_non_root_custom_properties(css_content)
    all_diagnostics.extend(diags)

    css_content, diags = resolve_var_references(css_content, variables)
    all_diagnostics.extend(diags)

    resolved_root_properties: list[tuple[str, str]] = []
    for prop_name, prop_value in root_properties:
        resolved_value, diags = resolve_var_references(prop_value, variables)
        resolved_root_properties.append((prop_name, resolved_value))
        all_diagnostics.extend(diags)

    return css_content, variables, resolved_root_properties, all_diagnostics


def preprocess_custom_properties(
    css_content: str,
) -> tuple[str, list[CssDiagnostic]]:
    css_content, _variables, _root_properties, diagnostics = (
        preprocess_custom_properties_with_metadata(css_content)
    )
    return css_content, diagnostics


# A character that continues a name or a number.
CSS_NAME_CHAR = r'[A-Za-z0-9_\-\u0080-\U0010FFFF]'

# The start of a name, an escape or a number.
CSS_TOKEN_START_RE = re.compile(rf'{CSS_NAME_CHAR}|\\|\+?\.?[0-9]')

# A run of comments, each running to the end when unterminated, or a unit
# the tokenizer reads whole, keeping any "/*" inside it: a string, ended
# by its quote or a newline (LF, CR or FF), an unquoted url(), or an
# escape. Adi.CSS_Parser.Strip_Comments reads the same units.
COMMENT_SCAN_RE = re.compile(rf'''
      (?: /\* .*? (?: \*/ | \Z ) )+
    | " (?: [^"\\\n\r\f] | \\ (?: \r\n | . ) )* "?
    | ' (?: [^'\\\n\r\f] | \\ (?: \r\n | . ) )* '?
    | (?<! {CSS_NAME_CHAR} ) (?i: url ) \( [ \t\n\r]*
      (?= [^"' \t\n\r)] ) (?: [^)\\] | \\. )* \)?
    | \\.
''', re.DOTALL | re.VERBOSE)


def strip_comments(css_content: str) -> str:
    """Drop the comments. A run after a name character and before the
    start of a name, an escape or a number leaves a space, so the tokens
    either side stay apart; elsewhere it leaves nothing, so a compound
    selector such as .a/**/:hover stays one."""
    def replace(m: re.Match) -> str:
        if not m.group().startswith('/*'):
            return m.group()
        before = css_content[m.start() - 1:m.start()]
        if (re.fullmatch(CSS_NAME_CHAR, before)
                and CSS_TOKEN_START_RE.match(css_content, m.end())):
            return ' '
        return ''

    return COMMENT_SCAN_RE.sub(replace, css_content)


def parse_stylesheet_with_diagnostics(
    css_content: str,
) -> tuple[ParsedStylesheet, list[CssDiagnostic]]:
    """Parse CSS content into rules plus root metadata/custom properties."""
    diagnostics: list[CssDiagnostic] = []

    css_content = strip_comments(css_content)
    css_content, media_queries = mark_media(css_content, diagnostics)

    # Preprocess custom properties (@property, :root, var())
    css_content, variables, root_properties, var_diagnostics = (
        preprocess_custom_properties_with_metadata(css_content)
    )
    diagnostics.extend(var_diagnostics)
    css_content = flatten_nesting(css_content, diagnostics)
    css_content = _drop_at_rules(css_content, diagnostics)

    rules: list[ParsedRule] = []

    #  Each :root declaration as a rule's: Adi.CSS_Parser's
    #  Build_Root_Metadata.
    validated_root_properties: dict[str, str] = {}
    for raw_name, written_value in root_properties:
        if is_widget_border_box(raw_name, written_value):
            continue
        prop_value = strip_important(written_value)
        if prop_value != written_value:
            diagnostics.append(
                CssDiagnostic(
                    code="important-ignored",
                    message=(f"!important for '{raw_name}' has no effect in a"
                             " widget stylesheet; the declaration applies"
                             " without it"),
                    selector=":root",
                    property_name=raw_name,
                    property_value=written_value,
                )
            )
        if not is_supported_property(raw_name):
            diagnostics.append(
                CssDiagnostic(
                    code="unsupported-property",
                    message=f"Unsupported property '{raw_name}'",
                    selector=":root",
                    property_name=raw_name,
                    property_value=prop_value,
                )
            )
            continue

        if raw_name == "box-sizing":
            diagnostics.append(widget_box_sizing_diagnostic(prop_value, ":root"))
        elif not take_declaration(validated_root_properties, raw_name, prop_value):
            diagnostics.append(
                CssDiagnostic(
                    code="invalid-property-value",
                    message=f"Invalid value for '{raw_name}'",
                    selector=":root",
                    property_name=raw_name,
                    property_value=prop_value,
                )
            )

    # Find all rules
    rule_pattern = re.compile(r'([^{}]+)\{([^{}]*)\}', re.DOTALL)

    media_block = 0
    for match in rule_pattern.finditer(css_content):
        selector_str = match.group(1).strip()
        #  The marks before a rule: the last says where it is
        while selector_str.startswith(MEDIA_MARK):
            mark, _, selector_str = selector_str.partition(";")
            media_block = int(mark[len(MEDIA_MARK):])
            selector_str = selector_str.strip()
        properties_str = match.group(2).strip()

        segments = [part.strip() for part in _split_selector_list(selector_str)]
        #  A block with nothing to select is lost whole, where a stray
        #  comma leaves the selectors beside it carrying it.
        #  Adi.CSS_Parser draws the same line.
        if not any(segments):
            diagnostics.append(
                CssDiagnostic(
                    code="malformed-selector",
                    message="A rule wants a selector",
                    selector=selector_str,
                )
            )
            continue
        for selector_text in segments:
            if not selector_text:
                continue
            selector, selector_diagnostics = parse_selector_with_diagnostics(selector_text)
            diagnostics.extend(selector_diagnostics)
            if selector is None:
                continue

            # Parse properties
            properties: dict[str, str] = {}
            for raw_name, written_value in split_declarations(properties_str):
                raw_name = raw_name.lower()
                if is_widget_border_box(raw_name, written_value):
                    continue
                prop_value = strip_important(written_value)
                if prop_value != written_value:
                    #  Adi.CSS_Parser reports the same at runtime.
                    diagnostics.append(
                        CssDiagnostic(
                            code="important-ignored",
                            message=(f"!important for '{raw_name}' has no effect in a"
                                     " widget stylesheet; the declaration applies"
                                     " without it"),
                            selector=selector_text,
                            property_name=raw_name,
                            property_value=written_value,
                        )
                    )

                if not is_supported_property(raw_name):
                    diagnostics.append(
                        CssDiagnostic(
                            code="unsupported-property",
                            message=f"Unsupported property '{raw_name}'",
                            selector=selector_text,
                            property_name=raw_name,
                            property_value=prop_value,
                        )
                    )
                    set_css_property(properties, raw_name, prop_value)
                    continue

                if raw_name == "box-sizing":
                    diagnostics.append(
                        widget_box_sizing_diagnostic(prop_value, selector_text))
                    continue

                if is_html_only(raw_name, prop_value):
                    #  Adi.CSS_Parser refuses the same in a widget sheet.
                    diagnostics.append(
                        CssDiagnostic(
                            code="html-view-only",
                            message=(f"'{raw_name}: {prop_value}' is laid out by the"
                                     " HTML view only; a widget stylesheet drops it"),
                            selector=selector_text,
                            property_name=raw_name,
                            property_value=prop_value,
                        )
                    )
                    continue

                if not take_declaration(properties, raw_name, prop_value):
                    diagnostics.append(
                        CssDiagnostic(
                            code="invalid-property-value",
                            message=f"Invalid value for '{raw_name}'",
                            selector=selector_text,
                            property_name=raw_name,
                            property_value=prop_value,
                        )
                    )

            rules.append(ParsedRule(
                selector=selector, properties=properties,
                media_block=media_block,
                media=media_queries[media_block - 1] if media_block else ""))

    return ParsedStylesheet(
        rules=rules,
        custom_properties=variables,
        root_properties=validated_root_properties,
    ), diagnostics


def parse_css_with_diagnostics(css_content: str) -> tuple[list[ParsedRule], list[CssDiagnostic]]:
    """Parse CSS content into rules and diagnostics."""
    stylesheet, diagnostics = parse_stylesheet_with_diagnostics(css_content)
    return stylesheet.rules, diagnostics


def parse_css(css_content: str) -> list[ParsedRule]:
    """Compatibility wrapper: parse CSS content into rules only."""
    stylesheet, _ = parse_stylesheet_with_diagnostics(css_content)
    return stylesheet.rules


def group_rules_by_widget(rules: list[ParsedRule]) -> dict[str, WidgetStyleGroup]:
    """Group rules by selector type + widget name. A selector with rules in
    an @media block has a group for them, and another for those after it."""
    groups: dict[str, WidgetStyleGroup] = {}
    current: dict[str, WidgetStyleGroup] = {}
    
    for rule in rules:
        name = rule.selector.name
        selector_type = rule.selector.selector_type
        part_kind = rule.selector.part_kind
        key = f"{selector_type}:{name}"
        
        group = current.get(key)
        if group is None or group.media_block != rule.media_block:
            number = 1 if group is None else group.number + 1
            group = WidgetStyleGroup(
                name=name, selector_type=selector_type,
                media_block=rule.media_block, media=rule.media, number=number)
            current[key] = group
            groups[key if number == 1 else f"{key}:{number}"] = group

        if part_kind not in group.parts:
            group.parts[part_kind] = PartStyleGroup(part_kind=part_kind)
        part_group = group.parts[part_kind]
        
        # If no states, it's the base rule
        if (not rule.selector.widget_states and
            not rule.selector.widget_negated_states and
            not rule.selector.part_states and
            not rule.selector.part_negated_states and
            not rule.selector.property_conditions):
            if part_group.base_rule is None:
                part_group.base_rule = rule
            else:
                merge_css_properties(part_group.base_rule.properties, rule.properties)
        else:
            state_key = rule.selector.get_unique_key()
            existing_rule = next(
                (
                    existing
                    for existing in part_group.state_rules
                    if existing.selector.get_unique_key() == state_key
                ),
                None,
            )

            if existing_rule is None:
                part_group.state_rules.append(rule)
            else:
                merge_css_properties(existing_rule.properties, rule.properties)

    assert_state_rule_limit(groups)
    return groups


def assert_state_rule_limit(groups: dict[str, WidgetStyleGroup]) -> None:
    """Refuse a selector whose state rules would overflow a Widget_Style."""
    for group in groups.values():
        for part_kind, part_group in sorted(group.parts.items()):
            count = len(part_group.state_rules)
            if count > MAX_STYLE_RULES:
                part = (
                    "" if part_kind == "Main_Part"
                    else f"::{part_css_name(part_kind)}"
                )
                raise StyleRuleLimitError(
                    f"{group.selector_type} '{group.name}'{part} has "
                    f"{count} state rules, more than the {MAX_STYLE_RULES} "
                    f"Adi.Widget_Styles.Max_Style_Rules allows"
                )


def to_ada_identifier(name: str) -> str:
    """Convert CSS name to valid Ada identifier"""
    # Replace hyphens with underscores
    name = name.replace('-', '_')
    # Capitalize first letter of each word
    parts = name.split('_')
    return '_'.join(part.capitalize() for part in parts)


def format_float(value: float) -> str:
    """Format float for Ada: a real literal, its exponent as Ada spells it."""
    if value == int(value):
        return f"{int(value)}.0"
    text = repr(value)
    if "e" in text:
        mantissa, exponent = text.split("e")
        if "." not in mantissa:
            mantissa += ".0"
        return f"{mantissa}E{exponent}"
    return text


def generate_length_ada(length: ParsedLength) -> str:
    """Generate Ada code for a length value"""
    if length.unit == "Calc":
        return f"Calc ({length.expr})"
    return f"{length.unit} ({format_float(length.amount)})"


def generate_color_ada(color: ParsedColor) -> str:
    """Generate Ada code for a color value"""
    if color.kind == "named":
        return f"C ({color.name})"
    elif color.kind == "rgb":
        return f"RGB ({color.r}, {color.g}, {color.b})"
    elif color.kind == "rgba":
        alpha = color.a if color.a is not None else 1.0
        return f"RGBA ({color.r}, {color.g}, {color.b}, {format_float(alpha)})"
    return "C (Black)"


def generate_box_ada(lengths: list[ParsedLength]) -> str:
    """Generate Ada code for box values (padding/margin)"""
    if len(lengths) == 1:
        return f"CSS_Box ({generate_length_ada(lengths[0])})"
    elif len(lengths) == 2:
        return f"CSS_Box ({generate_length_ada(lengths[0])}, {generate_length_ada(lengths[1])})"
    elif len(lengths) == 4:
        return (f"CSS_Box ({generate_length_ada(lengths[0])}, "
                f"{generate_length_ada(lengths[1])}, "
                f"{generate_length_ada(lengths[2])}, "
                f"{generate_length_ada(lengths[3])})")
    elif len(lengths) == 3:
        # top, horizontal, bottom
        return (f"CSS_Box ({generate_length_ada(lengths[0])}, "
                f"{generate_length_ada(lengths[1])}, "
                f"{generate_length_ada(lengths[2])}, "
                f"{generate_length_ada(lengths[1])})")
    return "CSS_Box (Zero_Length)"


def _parse_margin_token(value: str) -> Optional[MarginToken]:
    """Parse a single margin token: a length or 'auto'. Returns None on failure."""
    if value.strip().lower() == "auto":
        return "auto"
    return parse_length(value)


def _margin_tokens_to_four(tokens: list[MarginToken]) -> list[Optional[MarginToken]]:
    """Expand 1-4 CSS margin tokens to [top, right, bottom, left]."""
    if len(tokens) == 1:
        return [tokens[0], tokens[0], tokens[0], tokens[0]]
    if len(tokens) == 2:
        return [tokens[0], tokens[1], tokens[0], tokens[1]]
    if len(tokens) == 3:
        return [tokens[0], tokens[1], tokens[2], tokens[1]]
    if len(tokens) >= 4:
        return [tokens[0], tokens[1], tokens[2], tokens[3]]
    return [None, None, None, None]


def _generate_margin_token_ada(tok: MarginToken) -> str:
    """The Margin_Value one margin side carries: a length, or auto."""
    if tok == "auto":
        return "Auto_Margin"
    return f"Margin ({generate_length_ada(tok)})"


def box_lengths_to_four(lengths: list[ParsedLength]) -> list[ParsedLength]:
    """Expand 1-4 CSS box shorthand lengths to [top, right, bottom, left]."""
    if len(lengths) == 1:
        return [lengths[0], lengths[0], lengths[0], lengths[0]]
    if len(lengths) == 2:
        return [lengths[0], lengths[1], lengths[0], lengths[1]]
    if len(lengths) == 3:
        return [lengths[0], lengths[1], lengths[2], lengths[1]]
    if len(lengths) >= 4:
        return [lengths[0], lengths[1], lengths[2], lengths[3]]
    z = ParsedLength(0.0, "Px")
    return [z, z, z, z]


def generate_box_from_four_ada(sides: list[ParsedLength]) -> str:
    """Generate CSS_Box Ada expression from [top, right, bottom, left]."""
    return (
        f"CSS_Box ({generate_length_ada(sides[0])}, "
        f"{generate_length_ada(sides[1])}, "
        f"{generate_length_ada(sides[2])}, "
        f"{generate_length_ada(sides[3])})"
    )


def four_sides_to_box_lengths(sides: list[ParsedLength]) -> list[ParsedLength]:
    """Compress [top, right, bottom, left] to shortest 1-4 shorthand form."""
    top, right, bottom, left = sides
    if top == right == bottom == left:
        return [top]
    if top == bottom and right == left:
        return [top, right]
    if right == left:
        return [top, right, bottom]
    return [top, right, bottom, left]


EDGE_NAMES = ["Top", "Right", "Bottom", "Left"]
CORNER_NAMES = ["Top_Left", "Top_Right", "Bottom_Right", "Bottom_Left"]


#  What a declaration name holds where its value is `initial`: the
#  accumulator the clear goes through, and the index into it, so a
#  shorthand written after a longhand still takes the longhand's side.
#  None as the index names every value the property carries.
#  Adi.CSS_Parser reaches the same keys through Wide_Target_Of.
INITIAL_GROUPS: dict[str, tuple[str, Optional[int]]] = {
    "padding": ("padding", None),
    "margin": ("margin", None),
    "border-width": ("border-width", None),
    "border-style": ("border-style", None),
    "border-color": ("border-color", None),
    "border-radius": ("border-radius", None),
    "border": ("border", None),
    "gap": ("gap", None),
    "overflow": ("overflow", None),
    "list-style": ("list-style", None),
    "row-gap": ("gap", 0),
    "column-gap": ("gap", 1),
    "overflow-x": ("overflow", 0),
    "overflow-y": ("overflow", 1),
    "list-style-type": ("list-style", 0),
    "list-style-image": ("list-style", 1),
    "list-style-position": ("list-style", 2),
}

for _index, _edge in enumerate(("top", "right", "bottom", "left")):
    INITIAL_GROUPS[f"padding-{_edge}"] = ("padding", _index)
    INITIAL_GROUPS[f"margin-{_edge}"] = ("margin", _index)
INITIAL_GROUPS["margin-block"] = ("margin", (0, 2))
INITIAL_GROUPS["margin-inline"] = ("margin", (3, 1))
INITIAL_GROUPS["padding-block"] = ("padding", (0, 2))
INITIAL_GROUPS["padding-inline"] = ("padding", (3, 1))
for _edge, _index in (("top", 0), ("right", 1), ("bottom", 2), ("left", 3)):
    INITIAL_GROUPS[f"border-{_edge}-width"] = ("border-width", _index)
    INITIAL_GROUPS[f"border-{_edge}-style"] = ("border-style", _index)
    INITIAL_GROUPS[f"border-{_edge}-color"] = ("border-color", _index)
    INITIAL_GROUPS[f"border-{_edge}"] = ("border", _index)

for _index, _corner in enumerate(
        ("top-left", "top-right", "bottom-right", "bottom-left")):
    INITIAL_GROUPS[f"border-{_corner}-radius"] = ("border-radius", _index)


#  Every other property, as the composer steps `initial` on it comes to.
#  A shorthand clears each property it fills.
INITIAL_CLEARS: dict[str, list[str]] = {
    "color": ["Clear (Prop_Color)"],
    "background-color": ["Clear (Prop_Background_Color)"],
    "background-image": ["Clear (Prop_Background_Image)"],
    "width": ["Clear (Prop_Width)"],
    "height": ["Clear (Prop_Height)"],
    "min-width": ["Clear (Prop_Min_Width)"],
    "max-width": ["Clear (Prop_Max_Width)"],
    "min-height": ["Clear (Prop_Min_Height)"],
    "max-height": ["Clear (Prop_Max_Height)"],
    "font-family": ["Clear (Prop_Font_Family)"],
    "font": ["Clear (Prop_Font_Style)", "Clear (Prop_Font_Weight)", "Clear (Prop_Font_Size)",
             "Clear (Prop_Line_Height)", "Clear (Prop_Font_Family)"],
    "font-size": ["Clear (Prop_Font_Size)"],
    "font-weight": ["Clear (Prop_Font_Weight)"],
    "font-style": ["Clear (Prop_Font_Style)"],
    "text-align": ["Clear (Prop_Text_Align)"],
    "vertical-align": ["Clear (Prop_Vertical_Align)"],
    "text-decoration": ["Clear (Prop_Text_Decoration)"],
    "white-space": ["Clear (Prop_White_Space)"],
    "direction": ["Clear (Prop_Direction)"],
    "unicode-bidi": ["Clear (Prop_Unicode_Bidi)"],
    "text-overflow": ["Clear (Prop_Text_Overflow)"],
    "text-wrap-mode": ["Clear (Prop_Text_Wrap_Mode)"],
    "line-height": ["Clear (Prop_Line_Height)"],
    "object-fit": ["Clear (Prop_Object_Fit)"],
    "object-position": ["Clear (Prop_Object_Position)"],
    "opacity": ["Clear (Prop_Opacity)"],
    "cursor": ["Clear (Prop_Cursor)"],
    "visibility": ["Clear (Prop_Visibility)"],
    "display": ["Clear (Prop_Display)"],
    "position": ["Clear (Prop_Position)"],
    "top": ["Clear (Prop_Top)"],
    "right": ["Clear (Prop_Right)"],
    "bottom": ["Clear (Prop_Bottom)"],
    "left": ["Clear (Prop_Left)"],
    "inset": ["Clear (Prop_Top)", "Clear (Prop_Right)", "Clear (Prop_Bottom)",
              "Clear (Prop_Left)"],
    "flex-direction": ["Clear (Prop_Flex_Direction)"],
    "flex-wrap": ["Clear (Prop_Flex_Wrap)"],
    "flex-flow": ["Clear (Prop_Flex_Direction)", "Clear (Prop_Flex_Wrap)"],
    "justify-content": ["Clear (Prop_Justify_Content)"],
    "align-items": ["Clear (Prop_Align_Items)"],
    "align-self": ["Clear (Prop_Align_Self)"],
    "align-content": ["Clear (Prop_Align_Content)"],
    "justify-items": ["Clear (Prop_Justify_Items)"],
    "justify-self": ["Clear (Prop_Justify_Self)"],
    "place-content": ["Clear (Prop_Align_Content)", "Clear (Prop_Justify_Content)"],
    "place-items": ["Clear (Prop_Align_Items)", "Clear (Prop_Justify_Items)"],
    "place-self": ["Clear (Prop_Align_Self)", "Clear (Prop_Justify_Self)"],
    "flex": ["Clear (Prop_Flex_Grow)", "Clear (Prop_Flex_Shrink)",
             "Clear (Prop_Flex_Basis)"],
    "flex-grow": ["Clear (Prop_Flex_Grow)"],
    "flex-shrink": ["Clear (Prop_Flex_Shrink)"],
    "flex-basis": ["Clear (Prop_Flex_Basis)"],
    "order": ["Clear (Prop_Order)"],
    "grid-template-columns": ["Clear (Prop_Grid_Columns)"],
    "grid-template-rows": ["Clear (Prop_Grid_Rows)"],
    "grid-column": ["Clear (Prop_Grid_Column)",
                    "Clear (Prop_Grid_Column_Span)",
                    "Clear (Prop_Grid_Area, Line_Part (Column_Start_Line))",
                    "Clear (Prop_Grid_Area, Line_Part (Column_End_Line))"],
    "grid-row": ["Clear (Prop_Grid_Row)", "Clear (Prop_Grid_Row_Span)",
                 "Clear (Prop_Grid_Area, Line_Part (Row_Start_Line))",
                 "Clear (Prop_Grid_Area, Line_Part (Row_End_Line))"],
    "grid-area": ["Clear (Prop_Grid_Area)", "Clear (Prop_Grid_Row)",
                  "Clear (Prop_Grid_Column)", "Clear (Prop_Grid_Row_Span)",
                  "Clear (Prop_Grid_Column_Span)"],
    "grid-template": ["Clear (Prop_Grid_Rows)", "Clear (Prop_Grid_Columns)",
                      "Clear (Prop_Grid_Template_Areas)"],
    "grid": ["Clear (Prop_Grid_Rows)", "Clear (Prop_Grid_Columns)",
             "Clear (Prop_Grid_Template_Areas)", "Clear (Prop_Grid_Auto_Rows)",
             "Clear (Prop_Grid_Auto_Columns)", "Clear (Prop_Grid_Auto_Flow)"],
    "grid-auto-columns": ["Clear (Prop_Grid_Auto_Columns)"],
    "grid-auto-rows": ["Clear (Prop_Grid_Auto_Rows)"],
    "grid-auto-flow": ["Clear (Prop_Grid_Auto_Flow)"],
    "grid-template-areas": ["Clear (Prop_Grid_Template_Areas)"],
    "grid-column-start": ["Clear (Prop_Grid_Column)",
                          "Clear (Prop_Grid_Area, Line_Part (Column_Start_Line))"],
    "grid-row-start": ["Clear (Prop_Grid_Row)",
                       "Clear (Prop_Grid_Area, Line_Part (Row_Start_Line))"],
    "grid-column-end": ["Clear (Prop_Grid_Column_Span)",
                        "Clear (Prop_Grid_Area, Line_Part (Column_End_Line))"],
    "grid-row-end": ["Clear (Prop_Grid_Row_Span)",
                     "Clear (Prop_Grid_Area, Line_Part (Row_End_Line))"],
    "box-shadow": ["Clear (Prop_Box_Shadow)"],
    "outline": ["Clear (Prop_Outline_Width)", "Clear (Prop_Outline_Color)",
                "Clear (Prop_Outline_Style)"],
    "outline-width": ["Clear (Prop_Outline_Width)"],
    "outline-color": ["Clear (Prop_Outline_Color)"],
    "outline-style": ["Clear (Prop_Outline_Style)"],
    "outline-offset": ["Clear (Prop_Outline_Offset)"],
    "transition": ["Clear (Prop_Transition)"],
    "fill": ["Clear (Prop_Fill)"],
    "stroke": ["Clear (Prop_Stroke)"],
    "stroke-width": ["Clear (Prop_Stroke_Width)"],
    "fill-opacity": ["Clear (Prop_Fill_Opacity)"],
    "stroke-opacity": ["Clear (Prop_Stroke_Opacity)"],
    "fill-rule": ["Clear (Prop_Fill_Rule)"],
    "stroke-linecap": ["Clear (Prop_Stroke_Linecap)"],
    "stroke-linejoin": ["Clear (Prop_Stroke_Linejoin)"],
    "stroke-dasharray": ["Clear (Prop_Stroke_Dasharray)"],
    "stroke-dashoffset": ["Clear (Prop_Stroke_Dashoffset)"],
    "stroke-miterlimit": ["Clear (Prop_Stroke_Miterlimit)"],
}


class _Initial:
    """The value a cleared side, corner or axis carries while a rule is
    accumulated, which no parsed value can be mistaken for."""

    def __repr__(self) -> str:
        return "INITIAL"


INITIAL = _Initial()


def generate_border_style_from_four_ada(styles: list[str]) -> str:
    if styles[0] == styles[1] == styles[2] == styles[3]:
        return f"Border_Style ({styles[0]})"
    return (
        f"Border_Style ({styles[0]}, "
        f"{styles[1]}, "
        f"{styles[2]}, "
        f"{styles[3]})"
    )


def generate_border_color_from_four_ada(colors: list[ParsedColor]) -> str:
    top = generate_color_ada(colors[0])
    right = generate_color_ada(colors[1])
    bottom = generate_color_ada(colors[2])
    left = generate_color_ada(colors[3])
    if top == right == bottom == left:
        return f"Border_Color ({top})"
    return f"Border_Color ({top}, {right}, {bottom}, {left})"


def generate_border_width_ada(lengths: list[ParsedLength]) -> str:
    """Generate Ada code for border-width"""
    if len(lengths) == 1:
        return f"Border_Width ({generate_length_ada(lengths[0])})"
    elif len(lengths) == 2:
        return f"Border_Width ({generate_length_ada(lengths[0])}, {generate_length_ada(lengths[1])})"
    elif len(lengths) == 3:
        return (
            f"Border_Width ({generate_length_ada(lengths[0])}, "
            f"{generate_length_ada(lengths[1])}, "
            f"{generate_length_ada(lengths[2])}, "
            f"{generate_length_ada(lengths[1])})"
        )
    elif len(lengths) >= 4:
        return (f"Border_Width ({generate_length_ada(lengths[0])}, "
                f"{generate_length_ada(lengths[1])}, "
                f"{generate_length_ada(lengths[2])}, "
                f"{generate_length_ada(lengths[3])})")
    return "Border_Width (Zero_Length)"


def generate_border_radius_ada(lengths: list[ParsedLength]) -> str:
    """Generate Ada code for border-radius"""
    if len(lengths) == 1:
        return f"Radius ({generate_length_ada(lengths[0])})"
    elif len(lengths) == 2:
        return f"Radius ({generate_length_ada(lengths[0])}, {generate_length_ada(lengths[1])})"
    elif len(lengths) == 3:
        return (
            f"Radius ({generate_length_ada(lengths[0])}, "
            f"{generate_length_ada(lengths[1])}, "
            f"{generate_length_ada(lengths[2])}, "
            f"{generate_length_ada(lengths[1])})"
        )
    elif len(lengths) >= 4:
        return (f"Radius ({generate_length_ada(lengths[0])}, "
                f"{generate_length_ada(lengths[1])}, "
                f"{generate_length_ada(lengths[2])}, "
                f"{generate_length_ada(lengths[3])})")
    return "Radius (Zero_Length)"


GENERATED_PROPERTY_NAMES = {
    "color",
    "justify-items",
    "justify-self",
    "place-content",
    "place-items",
    "place-self",
    "font",
    "background-color",
    "background-image",
    "padding",
    "padding-top",
    "padding-right",
    "padding-bottom",
    "padding-left",
    "margin",
    "margin-top",
    "margin-right",
    "margin-bottom",
    "margin-left",
    "border-top",
    "border-right",
    "border-bottom",
    "border-left",
    "border-width",
    "border-top-width",
    "border-right-width",
    "border-bottom-width",
    "border-left-width",
    "border-color",
    "border-top-color",
    "border-right-color",
    "border-bottom-color",
    "border-left-color",
    "border-style",
    "border-top-style",
    "border-right-style",
    "border-bottom-style",
    "border-left-style",
    "border",
    "border-radius",
    "border-top-left-radius",
    "border-top-right-radius",
    "border-bottom-right-radius",
    "border-bottom-left-radius",
    "width",
    "height",
    "min-width",
    "max-width",
    "min-height",
    "max-height",
    "font-family",
    "font-size",
    "font-weight",
    "font-style",
    "text-align",
    "vertical-align",
    "text-decoration",
    "list-style-type",
    "list-style-image",
    "list-style-position",
    "list-style",
    "white-space",
    "direction",
    "unicode-bidi",
    "text-overflow",
    "text-wrap-mode",
    "line-height",
    "object-fit",
    "object-position",
    "opacity",
    "overflow",
    "overflow-x",
    "overflow-y",
    "cursor",
    "visibility",
    "display",
    "position",
    "top",
    "right",
    "bottom",
    "left",
    "inset",
    "flex-direction",
    "flex-wrap",
    "flex-flow",
    "justify-content",
    "align-items",
    "align-self",
    "align-content",
    "gap",
    "row-gap",
    "column-gap",
    "flex-grow",
    "flex-shrink",
    "flex-basis",
    "order",
    "grid-template-columns",
    "grid-template-rows",
    "grid-column",
    "grid-row",
    "grid-area",
    "flex",
    "margin-block",
    "margin-inline",
    "padding-block",
    "padding-inline",
    "grid-template",
    "grid-template-areas",
    "grid",
    "grid-auto-columns",
    "grid-auto-rows",
    "grid-auto-flow",
    "grid-column-start",
    "grid-row-start",
    "grid-column-end",
    "grid-row-end",
    "box-shadow",
    "outline-width",
    "outline-color",
    "outline-style",
    "outline-offset",
    "outline",
    "transition",
    "fill",
    "stroke",
    "stroke-width",
    "fill-opacity",
    "stroke-opacity",
    "fill-rule",
    "stroke-linecap",
    "stroke-linejoin",
    "stroke-dasharray",
    "stroke-dashoffset",
    "stroke-miterlimit",
}


def assert_property_spec_consistency() -> None:
    canonical_in_spec = {canonical_property_name(p) for p in all_supported_properties()
                         if p not in HTML_ONLY_PROPERTIES}
    missing_in_generator = canonical_in_spec - GENERATED_PROPERTY_NAMES
    missing_in_spec = GENERATED_PROPERTY_NAMES - canonical_in_spec
    if missing_in_generator or missing_in_spec:
        errors: list[str] = []
        if missing_in_generator:
            errors.append(
                "spec-only properties: " + ", ".join(sorted(missing_in_generator))
            )
        if missing_in_spec:
            errors.append(
                "generator-only properties: " + ", ".join(sorted(missing_in_spec))
            )
        raise RuntimeError("CSS spec mismatch: " + "; ".join(errors))


SIZE_SETTERS = {
    "width": ("Width", "preferred"),
    "height": ("Height", "preferred"),
    "min-width": ("Min_Width", "minimum"),
    "max-width": ("Max_Width", "maximum"),
    "min-height": ("Min_Height", "minimum"),
    "max-height": ("Max_Height", "maximum"),
}


def generate_style_chain_ada(properties: dict[str, str]) -> list[str]:
    """The composer steps one CSS rule block spells.

    Each entry is a setter call without its leading dot -- "Background
    (RGB (37, 99, 235))" -- so a caller renders a chain by prefixing one
    and indenting to taste.  A property whose values cascade separately
    yields a step per value it names.
    """
    fields = []
    padding_sides = None
    margin_sides = None
    border_width_sides = None
    border_style_sides = None
    border_color_sides = None
    border_radius_corners = None
    list_style_type = None
    list_style_image = None
    list_style_position = None
    overflow_x = None
    overflow_y = None
    gap_row = None
    gap_column = None
    gap_slot = None
    edge_index = {"top": 0, "right": 1, "bottom": 2, "left": 3}
    corner_index = {
        "top-left": 0,
        "top-right": 1,
        "bottom-right": 2,
        "bottom-left": 3,
    }

    #  A side this rule never names stays None, and is left out of the
    #  emitted value so the Ada cascade keeps what an earlier rule set.
    def ensure_padding_sides():
        nonlocal padding_sides
        if padding_sides is None:
            padding_sides = [None, None, None, None]
        return padding_sides

    def ensure_margin_sides():
        nonlocal margin_sides
        if margin_sides is None:
            margin_sides = [None, None, None, None]
        return margin_sides

    def ensure_border_width_sides():
        nonlocal border_width_sides
        if border_width_sides is None:
            border_width_sides = [None, None, None, None]
        return border_width_sides

    def ensure_border_style_sides():
        nonlocal border_style_sides
        if border_style_sides is None:
            border_style_sides = [None, None, None, None]
        return border_style_sides

    def ensure_border_color_sides():
        nonlocal border_color_sides
        if border_color_sides is None:
            border_color_sides = [None, None, None, None]
        return border_color_sides

    def ensure_border_radius_corners():
        nonlocal border_radius_corners
        if border_radius_corners is None:
            border_radius_corners = [None, None, None, None]
        return border_radius_corners
    
    #  A cleared side stands beside the sides a rule sets, so the group
    #  is emitted once whichever mix it holds.
    def clear_sides(sides, index):
        if index is None:
            return [INITIAL, INITIAL, INITIAL, INITIAL]
        if isinstance(index, tuple):
            for one in index:
                sides = clear_sides(sides, one)
            return sides
        if sides is None:
            sides = [None, None, None, None]
        sides[index] = INITIAL
        return sides

    for prop, value in properties.items():
        ada_field = None

        #  The CSS-wide keywords that come to the property's initial
        #  value: `initial`, and `unset` where the property does not
        #  inherit.  A property whose values cascade separately clears
        #  through the accumulator a value fills, so a shorthand written
        #  after a longhand still takes the longhand's side.
        if clears_to_initial(prop, value):
            group, index = INITIAL_GROUPS.get(prop, (None, None))
            if group == "padding":
                padding_sides = clear_sides(padding_sides, index)
            elif group == "margin":
                margin_sides = clear_sides(margin_sides, index)
            elif group == "border-width":
                border_width_sides = clear_sides(border_width_sides, index)
            elif group == "border-style":
                border_style_sides = clear_sides(border_style_sides, index)
            elif group == "border-color":
                border_color_sides = clear_sides(border_color_sides, index)
            elif group == "border-radius":
                border_radius_corners = clear_sides(
                    border_radius_corners, index)
            elif group == "border":
                border_width_sides = clear_sides(border_width_sides, index)
                border_style_sides = clear_sides(border_style_sides, index)
                border_color_sides = clear_sides(border_color_sides, index)
            elif group == "gap":
                if index is None or index == 0:
                    gap_row = INITIAL
                if index is None or index == 1:
                    gap_column = INITIAL
                if gap_slot is None:
                    gap_slot = len(fields)
                    fields.append(None)
            elif group == "overflow":
                if index is None or index == 0:
                    overflow_x = INITIAL
                if index is None or index == 1:
                    overflow_y = INITIAL
            elif group == "list-style":
                if index is None or index == 0:
                    list_style_type = INITIAL
                if index is None or index == 1:
                    list_style_image = INITIAL
                if index is None or index == 2:
                    list_style_position = INITIAL
            else:
                fields.extend(INITIAL_CLEARS[prop])
            continue

        # Color
        if prop == "color":
            color = parse_color(value)
            if color:
                ada_field = f"Text_Color ({generate_color_ada(color)})"
        
        # Background color
        elif prop in ("background-color", "background"):
            color = parse_color(value)
            if color:
                ada_field = f"Background ({generate_color_ada(color)})"

        # Background image
        elif prop == "background-image":
            low = value.lower()
            if low == "none":
                ada_field = "Background_Image (No_Background_Image)"
            else:
                grad = parse_linear_gradient(value)
                if grad is not None:
                    ada_field = (
                        "Background_Image ("
                        + generate_gradient_ada(grad) + ")"
                    )
                else:
                    uri = parse_css_url_function(value)
                    if uri is not None:
                        ada_field = f"Background_Image (Background_Image_URL ({ada_string_literal(uri)}))"

        # Padding
        elif prop == "padding":
            lengths = parse_box_values(value)
            if lengths:
                padding_sides = box_lengths_to_four(lengths)
        
        elif prop == "padding-top":
            length = parse_length(value)
            if length:
                ensure_padding_sides()[0] = length
        elif prop == "padding-right":
            length = parse_length(value)
            if length:
                ensure_padding_sides()[1] = length
        elif prop == "padding-bottom":
            length = parse_length(value)
            if length:
                ensure_padding_sides()[2] = length
        elif prop == "padding-left":
            length = parse_length(value)
            if length:
                ensure_padding_sides()[3] = length
        
        # Margin — each token may be a length or "auto"
        elif prop == "margin":
            tokens = parse_margin_box_values(value)
            if tokens:
                margin_sides = _margin_tokens_to_four(tokens)
        elif prop in ("margin-block", "margin-inline"):
            #  start [end], for left-to-right horizontal text.
            parts = split_css_whitespace_tokens(value)
            toks = [_parse_margin_token(t) for t in parts]
            if 1 <= len(toks) <= 2 and all(t is not None for t in toks):
                first, second = (0, 2) if prop == "margin-block" else (3, 1)
                ensure_margin_sides()[first] = toks[0]
                ensure_margin_sides()[second] = toks[-1]
        elif prop in ("padding-block", "padding-inline"):
            parts = split_css_whitespace_tokens(value)
            lens = [parse_length(t) for t in parts]
            if 1 <= len(lens) <= 2 and all(lens):
                first, second = (0, 2) if prop == "padding-block" else (3, 1)
                ensure_padding_sides()[first] = lens[0]
                ensure_padding_sides()[second] = lens[-1]
        elif prop == "margin-top":
            tok = _parse_margin_token(value)
            if tok is not None:
                ensure_margin_sides()[0] = tok
        elif prop == "margin-right":
            tok = _parse_margin_token(value)
            if tok is not None:
                ensure_margin_sides()[1] = tok
        elif prop == "margin-bottom":
            tok = _parse_margin_token(value)
            if tok is not None:
                ensure_margin_sides()[2] = tok
        elif prop == "margin-left":
            tok = _parse_margin_token(value)
            if tok is not None:
                ensure_margin_sides()[3] = tok
        
        # Border width
        elif prop == "border-width":
            lengths = parse_line_width_values(value)
            if lengths:
                border_width_sides = box_lengths_to_four(lengths)

        elif prop in ("border-top-width", "border-right-width", "border-bottom-width", "border-left-width"):
            length = parse_line_width(value)
            if length:
                side_name = prop[len("border-") : -len("-width")]
                ensure_border_width_sides()[edge_index[side_name]] = length
        
        # Border color
        elif prop == "border-color":
            color = parse_color(value)
            if color:
                border_color_sides = [color, color, color, color]

        elif prop in ("border-top-color", "border-right-color", "border-bottom-color", "border-left-color"):
            color = parse_color(value)
            if color:
                side_name = prop[len("border-") : -len("-color")]
                ensure_border_color_sides()[edge_index[side_name]] = color
        
        # Border style
        elif prop == "border-style":
            if value.lower() in BORDER_STYLE_MAP:
                style = BORDER_STYLE_MAP[value.lower()]
                border_style_sides = [style, style, style, style]

        elif prop in ("border-top-style", "border-right-style", "border-bottom-style", "border-left-style"):
            low = value.lower()
            if low in BORDER_STYLE_MAP:
                side_name = prop[len("border-") : -len("-style")]
                ensure_border_style_sides()[edge_index[side_name]] = BORDER_STYLE_MAP[low]
        
        # Border (shorthand)
        #  A longhand the shorthand omits is reset to its initial value
        #  (CSS Backgrounds 3 4.4), as Adi.CSS_Parser does.
        elif prop == "border":
            width, style, color = parse_border_shorthand_components(value)
            if width is not None:
                border_width_sides = [width, width, width, width]
            else:
                border_width_sides = clear_sides(border_width_sides, None)
            if style is not None:
                border_style_sides = [style, style, style, style]
            else:
                border_style_sides = clear_sides(border_style_sides, None)
            if color is not None:
                border_color_sides = [color, color, color, color]
            else:
                border_color_sides = clear_sides(border_color_sides, None)

        elif prop in ("border-top", "border-right", "border-bottom", "border-left"):
            width, style, color = parse_border_shorthand_components(value)
            side_name = prop[len("border-") :]
            idx = edge_index[side_name]
            if width is not None:
                ensure_border_width_sides()[idx] = width
            else:
                border_width_sides = clear_sides(border_width_sides, idx)
            if style is not None:
                ensure_border_style_sides()[idx] = style
            else:
                border_style_sides = clear_sides(border_style_sides, idx)
            if color is not None:
                ensure_border_color_sides()[idx] = color
            else:
                border_color_sides = clear_sides(border_color_sides, idx)
        
        # Border radius
        elif prop == "border-radius":
            lengths = parse_box_values(value)
            if lengths:
                border_radius_corners = box_lengths_to_four(lengths)

        elif prop in (
            "border-top-left-radius",
            "border-top-right-radius",
            "border-bottom-right-radius",
            "border-bottom-left-radius",
        ):
            length = parse_length(value)
            if length:
                corner_name = prop[len("border-") : -len("-radius")]
                ensure_border_radius_corners()[corner_index[corner_name]] = length
        
        # Sizes
        elif prop in SIZE_SETTERS:
            setter, kind = SIZE_SETTERS[prop]
            size = size_ada(value, kind)
            if size:
                ada_field = f"{setter} ({size})"

        # Font family
        elif prop == "font-family":
            name = value.strip()
            if css_text_fits(name):
                ada_field = f"Font_Family ({ada_string_literal(name)})"

        # Font size
        elif prop == "font-size":
            length = parse_font_size(value)
            if length:
                ada_field = f"Font_Size ({generate_length_ada(length)})"

        elif prop == "font":
            steps = parse_font_shorthand(value)
            if steps:
                fields.extend(steps)
            continue

        # Font weight
        elif prop == "font-weight":
            if value.lower() in FONT_WEIGHT_MAP:
                ada_field = f"Font_Weight ({FONT_WEIGHT_MAP[value.lower()]})"

        # Font style
        elif prop == "font-style":
            style = parse_font_style(value)
            if style:
                ada_field = f"Font_Style ({style})"

        # Text align
        elif prop == "text-align":
            if value.lower() in TEXT_ALIGN_MAP:
                ada_field = f"Text_Align ({TEXT_ALIGN_MAP[value.lower()]})"

        # Vertical align
        elif prop == "vertical-align":
            if value.lower() in VERTICAL_ALIGN_MAP:
                ada_field = f"Vertical_Align ({VERTICAL_ALIGN_MAP[value.lower()]})"

        # Text decoration
        elif prop == "text-decoration":
            parsed = parse_text_decoration(value)
            if parsed and not parsed[1]:
                ada_field = f"Text_Decoration ({parsed[0]})"

        # List style longhands/shorthand
        elif prop == "list-style-type":
            low = value.lower()
            if low in LIST_STYLE_TYPE_MAP:
                list_style_type = (
                    "List_Style_Type_Value'(Kind => "
                    f"{LIST_STYLE_TYPE_MAP[low]})")
            else:
                marker = parse_list_marker_string(value)
                if marker is not None:
                    list_style_type = f"List_String ({ada_string_literal(marker)})"

        elif prop == "list-style-image":
            low = value.lower()
            if low == "none":
                list_style_image = "No_List_Image"
            else:
                uri = parse_css_url_function(value)
                if uri is not None:
                    list_style_image = f"List_Image ({ada_string_literal(uri)})"

        elif prop == "list-style-position":
            low = value.lower()
            if low in LIST_STYLE_POSITION_MAP:
                list_style_position = LIST_STYLE_POSITION_MAP[low]

        elif prop == "list-style":
            parts = parse_list_style_shorthand(value)
            type_part = parts.get("type")
            if type_part is not None:
                low = type_part.lower()
                if low in LIST_STYLE_TYPE_MAP:
                    list_style_type = (
                    "List_Style_Type_Value'(Kind => "
                    f"{LIST_STYLE_TYPE_MAP[low]})")
                else:
                    marker = parse_list_marker_string(type_part)
                    if marker is not None:
                        list_style_type = f"List_String ({ada_string_literal(marker)})"

            image_part = parts.get("image")
            if image_part is not None:
                if image_part.lower() == "none":
                    list_style_image = "No_List_Image"
                else:
                    uri = parse_css_url_function(image_part)
                    if uri is not None:
                        list_style_image = f"List_Image ({ada_string_literal(uri)})"

            pos_part = parts.get("position")
            if pos_part is not None and pos_part in LIST_STYLE_POSITION_MAP:
                list_style_position = LIST_STYLE_POSITION_MAP[pos_part]

        # White space
        elif prop == "white-space":
            if value.lower() in WHITE_SPACE_MAP:
                ada_field = f"White_Space ({WHITE_SPACE_MAP[value.lower()]})"

        # Direction
        elif prop == "direction":
            if value.lower() in DIRECTION_MAP:
                ada_field = f"Direction ({DIRECTION_MAP[value.lower()]})"

        elif prop == "unicode-bidi":
            if value.lower() in UNICODE_BIDI_MAP:
                ada_field = f"Unicode_Bidi ({UNICODE_BIDI_MAP[value.lower()]})"

        # SVG painting
        elif prop in ("fill", "stroke"):
            paint = parse_paint(value)
            if paint is not None:
                ada_field = f"{'Fill' if prop == 'fill' else 'Stroke'} ({paint})"

        elif prop in ("fill-opacity", "stroke-opacity"):
            alpha = parse_alpha(value)
            if alpha is not None:
                setter = "Fill_Opacity" if prop == "fill-opacity" else "Stroke_Opacity"
                ada_field = f"{setter} ({format_float(alpha)})"

        elif prop in ("stroke-width", "stroke-dashoffset"):
            length = parse_svg_length(value, non_negative=prop == "stroke-width")
            if length is not None:
                setter = "Stroke_Width" if prop == "stroke-width" else "Stroke_Dashoffset"
                ada_field = f"{setter} ({generate_length_ada(length)})"

        elif prop == "stroke-dasharray":
            dashes = parse_dasharray(value)
            if dashes == []:
                ada_field = "Stroke_Dasharray (No_Dashes)"
            elif dashes is not None:
                listed = ", ".join(generate_length_ada(d) for d in dashes)
                ada_field = f"Stroke_Dasharray (Dashes ([{listed}]))"

        elif prop == "stroke-miterlimit":
            limit = parse_miterlimit(value)
            if limit is not None:
                ada_field = f"Stroke_Miterlimit ({format_float(limit)})"

        elif prop == "fill-rule":
            if value.lower() in FILL_RULE_MAP:
                ada_field = f"Fill_Rule ({FILL_RULE_MAP[value.lower()]})"

        elif prop == "stroke-linecap":
            if value.lower() in STROKE_LINECAP_MAP:
                ada_field = f"Stroke_Linecap ({STROKE_LINECAP_MAP[value.lower()]})"

        elif prop == "stroke-linejoin":
            if value.lower() in STROKE_LINEJOIN_MAP:
                ada_field = f"Stroke_Linejoin ({STROKE_LINEJOIN_MAP[value.lower()]})"

        # Text overflow
        elif prop == "text-overflow":
            if value.lower() in TEXT_OVERFLOW_MAP:
                ada_field = f"Text_Overflow ({TEXT_OVERFLOW_MAP[value.lower()]})"

        # Text wrap mode
        elif prop == "text-wrap-mode":
            if value.lower() in TEXT_WRAP_MODE_MAP:
                ada_field = f"Text_Wrap_Mode ({TEXT_WRAP_MODE_MAP[value.lower()]})"

        # Line height
        elif prop == "line-height":
            line_height = parse_line_height_ada(value)
            if line_height:
                ada_field = f"Line_Height ({line_height})"

        # Object fit
        elif prop == "object-fit":
            if value.lower() in OBJECT_FIT_MAP:
                ada_field = f"Object_Fit ({OBJECT_FIT_MAP[value.lower()]})"

        # Object position
        elif prop == "object-position":
            pos = parse_object_position(value)
            if pos:
                if pos.kind == "keyword":
                    ada_field = (
                        "Object_Position "
                        f"(Object_Position ({pos.h_keyword}, {pos.v_keyword}))"
                    )
                else:
                    ada_field = (
                        "Object_Position "
                        f"(Object_Position ({generate_length_ada(pos.x_offset)}, "
                        f"{generate_length_ada(pos.y_offset)}))"
                    )

        # Opacity
        elif prop == "opacity":
            # Defined over every number and clamped to the range, which is
            # also all Opacity_Value can hold.
            val = number_value(value)
            if val is not None:
                ada_field = f"Opacity ({format_float(min(1.0, max(0.0, val)))})"

        # Overflow shorthand/longhands.
        # There is no standalone Overflow field in Style_Rules: shorthand writes both axes.
        elif prop == "overflow":
            axes = parse_overflow_shorthand(value)
            if axes is not None:
                overflow_x, overflow_y = axes
            continue

        elif prop == "overflow-x":
            overflow_val = OVERFLOW_MAP.get(value.lower())
            if overflow_val is not None:
                overflow_x = overflow_val
            continue

        elif prop == "overflow-y":
            overflow_val = OVERFLOW_MAP.get(value.lower())
            if overflow_val is not None:
                overflow_y = overflow_val
            continue

        # Cursor
        elif prop == "cursor":
            if value.lower() in CURSOR_MAP:
                ada_field = f"Cursor_Style ({CURSOR_MAP[value.lower()]})"

        # Visibility
        elif prop == "visibility":
            if value.lower() in VISIBILITY_MAP:
                ada_field = f"Visibility ({VISIBILITY_MAP[value.lower()]})"

        # Display
        elif prop == "display":
            if value.lower() in DISPLAY_MAP:
                ada_field = f"Display ({DISPLAY_MAP[value.lower()]})"
        
        # Position
        elif prop == "position":
            if value.lower() in POSITION_MAP:
                ada_field = f"Position_Mode ({POSITION_MAP[value.lower()]})"

        # Inset offsets (top/right/bottom/left)
        elif prop == "top":
            if value.lower() == "auto":
                ada_field = "Top (Auto_Inset)"
            else:
                length = parse_length(value)
                if length:
                    ada_field = f"Top (Inset ({generate_length_ada(length)}))"
        elif prop == "right":
            if value.lower() == "auto":
                ada_field = "Right (Auto_Inset)"
            else:
                length = parse_length(value)
                if length:
                    ada_field = f"Right (Inset ({generate_length_ada(length)}))"
        elif prop == "bottom":
            if value.lower() == "auto":
                ada_field = "Bottom (Auto_Inset)"
            else:
                length = parse_length(value)
                if length:
                    ada_field = f"Bottom (Inset ({generate_length_ada(length)}))"
        elif prop == "left":
            if value.lower() == "auto":
                ada_field = "Left (Auto_Inset)"
            else:
                length = parse_length(value)
                if length:
                    ada_field = f"Left (Inset ({generate_length_ada(length)}))"
        elif prop == "inset":
            sides = parse_inset_shorthand(value)
            if sides is None:
                continue
            for field, side in zip(("Top", "Right", "Bottom", "Left"), sides):
                fields.append(f"{field} ({side})")
            continue

        # Flex direction
        elif prop == "flex-direction":
            if value.lower() in FLEX_DIRECTION_MAP:
                ada_field = f"Flex_Direction ({FLEX_DIRECTION_MAP[value.lower()]})"
        
        # Flex wrap
        elif prop == "flex-wrap":
            if value.lower() in FLEX_WRAP_MAP:
                ada_field = f"Flex_Wrap ({FLEX_WRAP_MAP[value.lower()]})"
        
        elif prop == "flex-flow":
            flow = parse_flex_flow(value)
            if flow:
                fields.extend((f"Flex_Direction ({flow[0]})", f"Flex_Wrap ({flow[1]})"))
            continue

        # Justify content
        elif prop == "justify-content":
            align = align_value(JUSTIFY_CONTENT_MAP, value, False)
            if align:
                ada_field = f"Justify_Content ({align})"
        
        # Align items
        elif prop == "align-items":
            align = align_value(ALIGN_ITEMS_MAP, value, True)
            if align:
                ada_field = f"Align_Items ({align})"
        
        # Align self
        elif prop == "align-self":
            align = align_value(ALIGN_SELF_MAP, value, True)
            if align:
                ada_field = f"Align_Self ({align})"
        
        # Align content
        elif prop == "align-content":
            align = align_value(ALIGN_CONTENT_MAP, value, False)
            if align:
                ada_field = f"Align_Content ({align})"

        elif prop in ("justify-items", "justify-self"):
            justify = parse_justify(value, prop == "justify-items")
            if justify:
                setter = "Justify_Items" if prop == "justify-items" else "Justify_Self"
                ada_field = f"{setter} ({justify})"

        elif prop in ("place-content", "place-items", "place-self"):
            steps = parse_place(prop, value)
            if steps:
                fields.extend(steps)
            continue
        
        # Gap (shorthand and individual)
        elif prop in ("gap", "row-gap", "column-gap"):
            #  One Style_Rules field holds both axes, so the shorthand and
            #  the two longhands are accumulated and emitted once. Two Gap
            #  fields in one aggregate would not compile.
            if prop == "gap":
                lengths = parse_box_values(value)
                if lengths:
                    gap_row = lengths[0]
                    gap_column = lengths[1] if len(lengths) >= 2 else lengths[0]
            else:
                length = parse_length(value)
                if length:
                    if prop == "row-gap":
                        gap_row = length
                    else:
                        gap_column = length
            #  Hold the spot of the first gap declaration so the field keeps
            #  its place in the aggregate.
            if gap_slot is None and (gap_row is not None or gap_column is not None):
                gap_slot = len(fields)
                fields.append(None)
        
        # Flex grow
        elif prop == "flex-grow":
            # A negative factor is invalid CSS, and Flex_Grow_Value starts
            # at zero, so emitting one yields Ada that will not compile.
            val = number_value(value, 0.0)
            if val is not None:
                ada_field = f"Flex_Grow ({format_float(val)})"
        
        # Flex shrink
        elif prop == "flex-shrink":
            val = number_value(value, 0.0)
            if val is not None:
                ada_field = f"Flex_Shrink ({format_float(val)})"
        
        # Flex basis
        elif prop == "flex":
            parsed_flex = parse_flex_shorthand(value)
            if parsed_flex is None:
                continue
            grow, shrink, basis = parsed_flex
            fields.append(f"Flex_Grow ({format_float(grow)})")
            fields.append(f"Flex_Shrink ({format_float(shrink)})")
            if basis == "auto":
                fields.append("Flex_Basis (Auto_Basis)")
            elif basis == "content":
                fields.append("Flex_Basis (Content_Basis)")
            else:
                fields.append(f"Flex_Basis (Basis ({generate_length_ada(basis)}))")
            continue

        elif prop == "flex-basis":
            if value.lower() == "auto":
                ada_field = "Flex_Basis (Auto_Basis)"
            elif value.lower() == "content":
                ada_field = "Flex_Basis (Content_Basis)"
            else:
                length = parse_length(value)
                if length:
                    ada_field = f"Flex_Basis (Basis ({generate_length_ada(length)}))"
        
        # Order
        elif prop == "order":
            val = integer_value(value)
            if val is not None:
                ada_field = f"Order ({val})"

        # Grid container
        elif property_validator(prop) == "grid-tracks":
            fields.extend(parse_grid_track_property(prop, value) or [])
            continue

        elif prop == "grid-template-areas":
            if value.strip().lower() == "none":
                ada_field = _grid_areas_field("")
            else:
                normal = grid_areas_normal_form(value)
                if normal is not None and css_text_fits(normal):
                    ada_field = _grid_areas_field(normal)

        #  A placement declaration names its lines, grid-area's parts,
        #  and the numeric fields as well where they hold the value.
        elif prop in ("grid-column-start", "grid-row-start"):
            axis = "Column" if prop == "grid-column-start" else "Row"
            lines = parse_grid_placement_lines(value, (f"{axis}_Start_Line",))
            if lines is None:
                continue
            #  A span here is the start's, which the numeric field
            #  cannot hold.
            parsed_line = parse_grid_line_start(value)
            if parsed_line is not None and parsed_line[0] != "span":
                fields.append(f"Grid_{axis} (Grid_{axis}_Value ({parsed_line[1]}))")
            fields.extend(_grid_lines_fields(lines))
            continue

        elif prop in ("grid-column-end", "grid-row-end"):
            axis = "Column" if prop == "grid-column-end" else "Row"
            lines = parse_grid_placement_lines(value, (f"{axis}_End_Line",))
            if lines is None:
                continue
            span = parse_grid_line_end(value, prop == "grid-column-end")
            if span is not None:
                fields.append(f"Grid_{axis}_Span (Grid_{axis}_Span_Value ({span}))")
            fields.extend(_grid_lines_fields(lines))
            continue

        elif prop == "grid-area":
            lines = parse_grid_placement_lines(value, GRID_LINE_EDGES)
            if lines is None:
                continue
            parsed_area = parse_grid_area(value)
            if parsed_area is not None:
                if parsed_area[0] == "name":
                    row, col, row_span, col_span = 0, 0, 1, 1
                else:
                    row, col, row_span, col_span = parsed_area[1]
                fields.append(f"Grid_Row (Grid_Row_Value ({row}))")
                fields.append(f"Grid_Column (Grid_Column_Value ({col}))")
                fields.append(f"Grid_Row_Span (Grid_Row_Span_Value ({row_span}))")
                fields.append(f"Grid_Column_Span (Grid_Column_Span_Value ({col_span}))")
            fields.extend(_grid_lines_fields(lines))
            continue

        # Grid item placement
        elif prop in ("grid-column", "grid-row"):
            axis = "Column" if prop == "grid-column" else "Row"
            lines = parse_grid_placement_lines(
                value, (f"{axis}_Start_Line", f"{axis}_End_Line"))
            if lines is None:
                continue
            start, span = parse_grid_placement(value, column=prop == "grid-column")
            if value.strip().lower() == "auto":
                #  The initial value: both fields auto.
                start, span = 0, 1
            if start is not None:
                fields.append(f"Grid_{axis} (Grid_{axis}_Value ({start}))")
            if span is not None:
                fields.append(f"Grid_{axis}_Span (Grid_{axis}_Span_Value ({span}))")
            fields.extend(_grid_lines_fields(lines))
            continue

        # Box shadow
        elif prop == "box-shadow":
            if _first_list_item(value).strip().lower() == "none":
                ada_field = "Box_Shadow (No_Shadow)"
            else:
                shadow = parse_box_shadow(value)
                if shadow:
                    ada_field = (f"Box_Shadow (Shadow ("
                                f"{generate_length_ada(shadow.offset_x)}, "
                                f"{generate_length_ada(shadow.offset_y)}, "
                                f"{generate_length_ada(shadow.blur_radius)}, "
                                f"{generate_length_ada(shadow.spread_radius)}, "
                                f"{generate_color_ada(shadow.color)}))")

        # Outline
        elif prop == "outline-width":
            length = parse_line_width(value)
            if length:
                ada_field = f"Outline_Width ({generate_length_ada(length)})"

        elif prop == "outline-color":
            color = parse_color(value)
            if color:
                ada_field = f"Outline_Color ({generate_color_ada(color)})"

        elif prop == "outline-style":
            if value.lower() in OUTLINE_STYLE_MAP:
                ada_field = f"Outline_Style ({OUTLINE_STYLE_MAP[value.lower()]})"

        elif prop == "outline-offset":
            length = parse_length(value)
            if length:
                ada_field = f"Outline_Offset ({generate_length_ada(length)})"

        #  An omitted longhand is reset to its initial value.
        elif prop == "outline":
            parts = split_css_whitespace_tokens(value)
            named = set()
            for part in parts:
                if part.lower() in OUTLINE_STYLE_MAP:
                    fields.append(f"Outline_Style ({OUTLINE_STYLE_MAP[part.lower()]})")
                    named.add("Style")
                    continue
                color = parse_color(part)
                if color:
                    fields.append(f"Outline_Color ({generate_color_ada(color)})")
                    named.add("Color")
                    continue
                length = parse_line_width(part)
                if length:
                    fields.append(f"Outline_Width ({generate_length_ada(length)})")
                    named.add("Width")
            for longhand in ("Style", "Width", "Color"):
                if longhand not in named:
                    fields.append(f"Clear (Prop_Outline_{longhand})")
            continue  # Skip adding ada_field since we handled it

        # Transition
        elif prop == "transition":
            transition = parse_transition(value)
            if transition:
                ada_field = (
                    f"Transition ((Duration => {format_float(transition.duration_seconds)}, "
                    f"Easing => {transition.easing}, "
                    f"Properties => {transition.property_set}))"
                )

        if ada_field:
            fields.append(ada_field)

    #  A group naming all four sides is one step; a rule naming some of
    #  them takes a step per side, which is what leaves the rest to the
    #  cascade.  A side `initial` cleared is a step of its own on the
    #  same terms, and four of them are the whole-property clear.
    def emit_group(setter, prop, names, values, whole, element):
        if values is None or all(v is None for v in values):
            return
        if all(v is INITIAL for v in values):
            fields.append(f"Clear ({prop})")
        elif all(v is not None for v in values) and not any(
                v is INITIAL for v in values):
            fields.append(f"{setter} ({whole(values)})")
        else:
            for name, value in zip(names, values):
                if value is INITIAL:
                    fields.append(f"Clear ({prop}, {name})")
                elif value is not None:
                    fields.append(f"{setter} ({name}, {element(value)})")

    def length_element(v: ParsedLength) -> str:
        return generate_length_ada(v)

    emit_group(
        "Padding", "Prop_Padding", EDGE_NAMES, padding_sides,
        generate_box_from_four_ada, length_element)

    #  Margin takes auto per side, which no CSS_Box_Value carries, so a
    #  rule naming one goes side by side whether or not it names all four.
    if margin_sides is not None and not all(v is None for v in margin_sides):
        if all(v is INITIAL for v in margin_sides):
            fields.append("Clear (Prop_Margin)")
        elif (all(v is not None for v in margin_sides)
                and all(isinstance(v, ParsedLength) for v in margin_sides)):
            box_expr = generate_box_from_four_ada(list(margin_sides))
            fields.append(f"Margin ({box_expr})")
        else:
            for name, v in zip(EDGE_NAMES, margin_sides):
                if v is INITIAL:
                    fields.append(f"Clear (Prop_Margin, {name})")
                elif v is not None:
                    fields.append(
                        f"Margin ({name}, {_generate_margin_token_ada(v)})")
    emit_group(
        "Border_Width", "Prop_Border_Width", EDGE_NAMES, border_width_sides,
        lambda v: generate_border_width_ada(four_sides_to_box_lengths(v)),
        length_element)
    emit_group(
        "Border_Style", "Prop_Border_Style", EDGE_NAMES, border_style_sides,
        generate_border_style_from_four_ada,
        lambda v: v)
    emit_group(
        "Border_Color", "Prop_Border_Color", EDGE_NAMES, border_color_sides,
        generate_border_color_from_four_ada,
        generate_color_ada)
    emit_group(
        "Radius", "Prop_Border_Radius", CORNER_NAMES, border_radius_corners,
        lambda v: generate_border_radius_ada(four_sides_to_box_lengths(v)),
        length_element)
    if list_style_type is INITIAL:
        fields.append("Clear (Prop_List_Style_Type)")
    elif list_style_type is not None:
        fields.append(f"List_Style_Type ({list_style_type})")
    if list_style_image is INITIAL:
        fields.append("Clear (Prop_List_Style_Image)")
    elif list_style_image is not None:
        fields.append(f"List_Style_Image ({list_style_image})")
    if list_style_position is INITIAL:
        fields.append("Clear (Prop_List_Style_Position)")
    elif list_style_position is not None:
        fields.append(f"List_Style_Position ({list_style_position})")
    if gap_slot is not None:
        #  A rule that names one axis must say so, or the cascade cannot
        #  tell it from one that set the other axis to zero.
        steps = []
        if gap_row is INITIAL and gap_column is INITIAL:
            steps.append("Clear (Prop_Gap)")
        else:
            if gap_row is INITIAL:
                steps.append("Clear (Prop_Gap, Gap_Row_Part)")
                gap_row = None
            if gap_column is INITIAL:
                steps.append("Clear (Prop_Gap, Gap_Column_Part)")
                gap_column = None
            if gap_row is not None and gap_column is not None:
                if gap_row == gap_column:
                    steps.append(
                        f"Gap (Gap ({generate_length_ada(gap_row)}))")
                else:
                    steps.append(
                        f"Gap (Gap ({generate_length_ada(gap_row)}, "
                        f"{generate_length_ada(gap_column)}))")
            elif gap_row is not None:
                steps.append(
                    f"Gap (Gap_Row ({generate_length_ada(gap_row)}))")
            elif gap_column is not None:
                steps.append(
                    f"Gap (Gap_Column ({generate_length_ada(gap_column)}))")
        fields[gap_slot:gap_slot + 1] = steps
    if overflow_x is INITIAL and overflow_y is INITIAL:
        fields.append("Clear (Prop_Overflow)")
    else:
        if overflow_x is INITIAL:
            fields.append("Clear (Prop_Overflow_X)")
        elif overflow_x is not None:
            fields.append(f"Overflow_X ({overflow_x})")
        if overflow_y is INITIAL:
            fields.append("Clear (Prop_Overflow_Y)")
        elif overflow_y is not None:
            fields.append(f"Overflow_Y ({overflow_y})")

    return fields


def generate_selector_ada(
    selector: ParsedSelector, properties_package: Optional[str] = None
) -> str:
    """Generate Ada selector expression"""
    parts = []
    
    for state in selector.widget_states:
        parts.append(f"When_State ({state.value})")
    
    for state in selector.widget_negated_states:
        parts.append(f"When_Not ({state.value})")

    for state in selector.part_states:
        parts.append(f"When_Part_State ({state.value})")

    for state in selector.part_negated_states:
        parts.append(f"When_Part_Not ({state.value})")

    for condition in selector.property_conditions:
        if not properties_package:
            raise PropertyPackageMissing(
                "this stylesheet selects on widget properties "
                f"('[{condition.name}]'); name the package that declares "
                "them with --properties-package"
            )
        #  The instantiation and the enumeration literal are named
        #  rather than the text compared, so a property or a value the
        #  application never declared is a compile error at the
        #  generated sheet. An enumeration literal resolves against the
        #  parameter type, so two properties sharing a value name --
        #  [power="on"] and [state="on"] -- reach the right one each.
        instance = f"{properties_package}.{to_ada_identifier(condition.name)}"
        if condition.value is None:
            call = "When_Not_Property_Set" if condition.negated \
                else "When_Property_Set"
            parts.append(f"{call} ({instance}.Id)")
        else:
            call = "When_Not_Property" if condition.negated else "When_Property"
            literal = to_ada_identifier(condition.value)
            parts.append(
                f"{call} ({instance}.Value ({properties_package}.{literal}))"
            )

    if not parts:
        return "Any_State"
    
    return " and ".join(parts)


def generate_state_description(selector: ParsedSelector) -> str:
    """Generate human-readable description of states"""
    parts = []
    
    for state in selector.widget_states:
        parts.append(f"widget {state.value}")
    
    for state in selector.widget_negated_states:
        parts.append(f"widget not {state.value}")

    for state in selector.part_states:
        parts.append(f"part {state.value}")

    for state in selector.part_negated_states:
        parts.append(f"part not {state.value}")

    for condition in selector.property_conditions:
        text = f"[{condition.name}]" if condition.value is None \
            else f'[{condition.name}="{condition.value}"]'
        parts.append(f":not({text})" if condition.negated else text)

    return ", ".join(parts) if parts else "base"


def stylesheet_names_properties(groups: dict[str, "WidgetStyleGroup"]) -> bool:
    """Whether any rule in these groups carries a property condition."""
    return any(
        rule.selector.property_conditions
        for group in groups.values()
        for part_group in group.parts.values()
        for rule in part_group.state_rules
    )


def part_label(part_kind: str) -> str:
    """Convert Part_Kind name to a compact label, e.g. Label_Part -> Label."""
    if part_kind.endswith("_Part"):
        return part_kind[:-5]
    return part_kind


def part_css_name(part_kind: str) -> str:
    """The name a stylesheet gives a Part_Kind, e.g. Scroll_X_Part -> scroll-x."""
    for css_name, kind in SUPPORTED_PARTS.items():
        if kind == part_kind:
            return css_name
    return part_label(part_kind).lower()


def selector_label(selector_type: str) -> str:
    if selector_type == "id":
        return "Id"
    if selector_type == "tag":
        return "Tag"
    return "Class"


def style_name_prefix(group: "WidgetStyleGroup", part_kind: str) -> str:
    """Name prefix for generated style constants."""
    base = group.bundle
    return base if part_kind == "Main_Part" else f"{base}_{part_label(part_kind)}"


def widget_style_const_name(group: "WidgetStyleGroup", part_kind: str) -> str:
    """Generated Widget_Style constant name for this widget part."""
    prefix = style_name_prefix(group, part_kind)
    return f"{prefix}_Widget"


def custom_property_ada_name(name: str) -> str:
    base = name[2:] if name.startswith("--") else name
    return f"Var_{to_ada_identifier(base)}"


def infer_typed_custom_property(name: str, value: str) -> Optional[TypedCustomProperty]:
    parsed_string = parse_css_quoted_string(value)
    if parsed_string is not None:
        return TypedCustomProperty(
            name=name,
            ada_name=custom_property_ada_name(name),
            ada_type="String",
            ada_expr=ada_string_literal(parsed_string),
        )

    parsed_length = parse_length(value)
    if parsed_length is not None:
        return TypedCustomProperty(
            name=name,
            ada_name=custom_property_ada_name(name),
            ada_type="Length_Value",
            ada_expr=generate_length_ada(parsed_length),
        )

    parsed_color = parse_color(value)
    if parsed_color is not None:
        return TypedCustomProperty(
            name=name,
            ada_name=custom_property_ada_name(name),
            ada_type="Color_Value",
            ada_expr=generate_color_ada(parsed_color),
        )

    if _is_float(value):
        return TypedCustomProperty(
            name=name,
            ada_name=custom_property_ada_name(name),
            ada_type="Float",
            ada_expr=format_float(float(value)),
        )

    return None


def generate_style_chain(
    steps_by_rule: list[tuple[Optional[str], str, list[str]]],
    indent: str,
    where: str,
) -> list[str]:
    """Render one composer chain.

    Each entry is (comment, selector, steps): the base rule carries no
    selector, a state rule carries the State_Selector expression that
    moves the active rule, and steps are what generate_style_chain_ada
    answered.
    """
    total = sum(len(steps) for _, _, steps in steps_by_rule)
    if total > MAX_CHAIN_SLOTS:
        raise ChainTooLong(
            f"{where} names {total} properties, past the "
            f"{MAX_CHAIN_SLOTS} one chain holds"
        )

    lines = [f"{indent}  Style_Of"]
    for comment, selector, steps in steps_by_rule:
        if selector is not None:
            if comment:
                lines.append(f"{indent}  --  {comment}")
            lines.append(f"{indent}  .On ({selector})")
        for step in steps:
            lines.append(f"{indent}     .{step}")
    lines.append(f"{indent}  .Build;")
    return lines


def widget_style_chain(
    group: "WidgetStyleGroup",
    part_group,
    indent: str,
    where: str,
    properties_package: Optional[str] = None,
) -> list[str]:
    """The chain for one selector-and-part, base rule then state rules."""
    steps_by_rule: list[tuple[Optional[str], str, list[str]]] = []
    if part_group.base_rule:
        steps_by_rule.append(
            (None, None, generate_style_chain_ada(part_group.base_rule.properties))
        )
    for rule in part_group.state_rules:
        steps_by_rule.append(
            (generate_state_description(rule.selector),
             generate_selector_ada(rule.selector, properties_package),
             generate_style_chain_ada(rule.properties))
        )
    return generate_style_chain(steps_by_rule, indent, where)


def generate_style_declarations(groups: dict[str, WidgetStyleGroup],
                                indent: str = "   ",
                                properties_package: Optional[str] = None
                                ) -> list[str]:
    """Generate Ada style constant declarations without package wrapper.

    Returns a list of Ada source lines declaring a Widget_Style constant
    per selector-and-part and a Part_Style_Array bundle per selector.
    Suitable for embedding inside another package body.
    """
    lines: list[str] = []

    for _group_key, group in groups.items():
        widget_name = group.name
        part_items = sorted(
            group.parts.items(),
            key=lambda kv: (0 if kv[0] == "Main_Part" else 1, kv[0])
        )

        for part_kind, part_group in part_items:
            part_suffix = "" if part_kind == "Main_Part" else f"::{part_css_name(part_kind)}"
            ws_name = widget_style_const_name(group, part_kind)
            where = f"{group.selector_type} '{widget_name}'{part_suffix}"

            lines.append(f"{indent}--  Style for {where}")
            lines.append(f"{indent}{ws_name} : constant Widget_Style :=")
            lines.extend(
                widget_style_chain(
                    group, part_group, indent, where, properties_package))
            lines.append("")

        # Part_Style_Array bundle
        lines.append(f"{indent}--  Part styles bundle for {group.selector_type} '{widget_name}'")
        lines.append(f"{indent}{group.bundle}_Part_Styles : constant Part_Style_Array := [")
        for part_kind, _part_group in part_items:
            sn = widget_style_const_name(group, part_kind)
            lines.append(
                f"{indent}   {part_kind} => (Style => {sn}, Enabled => True),"
            )
        lines.append(f"{indent}   others => <>")
        lines.append(f"{indent}];")
        lines.append("")

    return lines


def selector_entry_exprs(groups: dict[str, WidgetStyleGroup]) -> list[str]:
    """The Static_Style_Entry for each selector, in stylesheet order."""
    entries = []
    for group in groups.values():
        kind = selector_label(group.selector_type)
        media = (f",\n         Media => {ada_string_literal(group.media)}"
                 if group.media else "")
        entries.append(
            f'Adi.CSS_Source.{kind}_Entry'
            f' ("{group.name}", {group.bundle}_Part_Styles{media})'
        )
    return entries


def generate_selector_registration_decl(
    prefix: str = "Register_Selectors", indent: str = "   "
) -> list[str]:
    """Declare the stylesheet's registration procedure."""
    return [
        f"{indent}--  Register every selector this stylesheet defines, in",
        f"{indent}--  source order. A consumer that knows only the package",
        f"{indent}--  name can install the whole sheet without reparsing the",
        f"{indent}--  CSS or guessing which constants exist.",
        f"{indent}procedure {prefix}",
        f"{indent}  (S : in out Adi.CSS_Source.Style_Source);",
        "",
    ]


def generate_selector_registration_body(
    groups: dict[str, WidgetStyleGroup],
    prefix: str = "Register_Selectors",
    indent: str = "   ",
) -> list[str]:
    """Emit the registration procedure and its one-entry helpers.

    One procedure per selector, so a sheet registers in source order with
    one Static_Style_Entry temporary alive at a time.
    """
    entries = selector_entry_exprs(groups)
    lines: list[str] = []
    for i, entry in enumerate(entries, start=1):
        lines += [
            f"{indent}procedure {prefix}_{i}",
            f"{indent}  (S : in out Adi.CSS_Source.Style_Source) is",
            f"{indent}begin",
            f"{indent}   Adi.CSS_Source.Add_Static_Entry (S, {entry});",
            f"{indent}end {prefix}_{i};",
            #  Separate frames, one selector's entry in each.
            f"{indent}pragma No_Inline ({prefix}_{i});",
            "",
        ]
    lines += [
        f"{indent}procedure {prefix}",
        f"{indent}  (S : in out Adi.CSS_Source.Style_Source) is",
        f"{indent}begin",
    ]
    if entries:
        for i in range(1, len(entries) + 1):
            lines.append(f"{indent}   {prefix}_{i} (S);")
    else:
        #  The declarative part sits between the `is` and the `begin`.
        lines.insert(len(lines) - 1, f"{indent}   pragma Unreferenced (S);")
        lines.append(f"{indent}   null;")
    lines += [f"{indent}end {prefix};", ""]
    return lines


def generate_ada_package(
    stylesheet_or_groups,
    groups_or_package_name,
    package_name: Optional[str] = None,
    properties_package: Optional[str] = None,
) -> str:
    """Generate complete Ada package"""
    if package_name is None:
        stylesheet = ParsedStylesheet(rules=[])
        groups = stylesheet_or_groups
        package_name = groups_or_package_name
    else:
        stylesheet = stylesheet_or_groups
        groups = groups_or_package_name

    root_properties = stylesheet.root_properties
    typed_custom_properties = [
        typed for name, value in stylesheet.custom_properties.items()
        if (typed := infer_typed_custom_property(name, value)) is not None
    ]

    lines = [
        f"--  Auto-generated from CSS",
        f"--  Do not edit manually",
        f"",
        f"pragma Ada_2022;",
        f"",
        f"with Adi.CSS_Parser;",
        f"with Adi.CSS_Source;",
        f"with Adi.CSS_Styles;   use Adi.CSS_Styles;",
        f"with Adi.Widget;       use Adi.Widget;",
        f"with Adi.Widget_Styles; use Adi.Widget_Styles;",
    ]
    if properties_package and stylesheet_names_properties(groups):
        lines.append(f"with {properties_package};")
    lines += [
        f"",
        f"--  The constants below intern as this package elaborates, so the",
        f"--  stores behind Intern_Rules and Build are wanted first.",
        f"pragma Elaborate_All (Adi.Widget_Styles);",
        f"",
        f"package {package_name} is",
        f"",
    ]

    root_font_value = root_properties.get("font-size")
    parsed_root_font = parse_length(root_font_value) if root_font_value else None

    if parsed_root_font is not None:
        lines.append("   function Has_Root_Font_Size return Boolean is (True);")
        lines.append(
            f"   function Root_Font_Size return Length_Value is ({generate_length_ada(parsed_root_font)});"
        )
    else:
        lines.append("   function Has_Root_Font_Size return Boolean is (False);")
        lines.append("   function Root_Font_Size return Length_Value is (Default_Font_Size);")

    if root_properties:
        lines.append("")
        lines.append("   function Has_Root_Styles return Boolean is (True);")
        lines.append("   Root_Style : constant Widget_Style :=")
        lines.extend(
            generate_style_chain(
                [(None, None, generate_style_chain_ada(root_properties))],
                "   ", ":root"))
        lines.append("")
        lines.append("   Root_Part_Styles : constant Part_Style_Array :=")
        lines.append("     [")
        lines.append("      Main_Part => (Style => Root_Style, Enabled => True),")
        lines.append("      others => <>")
        lines.append("   ];")
    else:
        lines.append("")
        lines.append("   function Has_Root_Styles return Boolean is (False);")
        lines.append("   Root_Part_Styles : constant Part_Style_Array := Empty_Part_Styles;")

    lines.append("")
    lines.append("   function Root_Metadata return Adi.CSS_Parser.Stylesheet_Metadata is")
    lines.append("     (")
    lines.append("      Has_Root_Style => Has_Root_Styles,")
    lines.append("      Root_Styles => Root_Part_Styles,")
    lines.append("      Has_Root_Font_Size => Has_Root_Font_Size,")
    lines.append("      Root_Font_Size => Root_Font_Size);")

    if typed_custom_properties:
        lines.append("")
        for typed in typed_custom_properties:
            lines.append(
                f"   function {typed.ada_name} return {typed.ada_type} is ({typed.ada_expr});"
            )
        lines.append("")
    
    for _group_key, group in groups.items():
        widget_name = group.name
        part_items = sorted(
            group.parts.items(),
            key=lambda kv: (0 if kv[0] == "Main_Part" else 1, kv[0])
        )

        for part_kind, part_group in part_items:
            part_suffix = "" if part_kind == "Main_Part" else f"::{part_css_name(part_kind)}"
            widget_style_name = widget_style_const_name(group, part_kind)
            where = f"{group.selector_type} '{widget_name}'{part_suffix}"

            lines.append(f"   --  Style for {where}")
            lines.append(f"   {widget_style_name} : constant Widget_Style :=")
            lines.extend(
                widget_style_chain(
                    group, part_group, "   ", where, properties_package))
            lines.append("")

        # Bundle all known parts for one-call Set_Part_Styles.
        lines.append(f"   --  Part styles bundle for {group.selector_type} '{widget_name}'")
        lines.append(f"   {group.bundle}_Part_Styles : constant Part_Style_Array :=")
        lines.append(f"     [")
        for part_kind, _part_group in part_items:
            style_name = widget_style_const_name(group, part_kind)
            lines.append(
                f"      {part_kind} => (Style => {style_name}, Enabled => True),"
            )
        lines.append(f"      others => <>")
        lines.append(f"   ];")
        lines.append(f"")

    lines.extend(generate_selector_registration_decl())
    lines.append(f"end {package_name};")

    return with_calc_context("\n".join(lines))


def with_calc_context(code: str) -> str:
    """Code building a Calc length withs Adi.CSS_Calc, whose Expr builds
    it, and elaborates it first: the constants call it as they
    elaborate. Both go before the compilation unit."""
    if not re.search(r"\bCalc \((?:\(|Min |Max )", code) or "with Adi.CSS_Calc;" in code:
        return code
    lines = code.split("\n")
    for i, line in enumerate(lines):
        if re.match(r"(private )?package ", line):
            lines[i:i] = ["with Adi.CSS_Calc; use Adi.CSS_Calc;",
                          "pragma Elaborate_All (Adi.CSS_Calc);", ""]
            break
    return "\n".join(lines)


def generate_parent_package(
    all_groups: dict[str, WidgetStyleGroup],
    package_name: str,
    child_names: list[str],
    group_to_child: dict[str, str],
) -> str:
    """Generate a parent package that re-exports Widget_Style and Part_Style_Array
    constants from child packages via renames."""
    lines = [
        "--  Auto-generated from CSS",
        "--  Do not edit manually",
        "",
        "pragma Ada_2022;",
        "",
    ]
    for cn in child_names:
        lines.append(f"with {cn};")
    lines.append(f"with Adi.CSS_Source;")
    lines.append(f"with Adi.CSS_Styles;    use Adi.CSS_Styles;")
    lines.append(f"with Adi.Widget;        use Adi.Widget;")
    lines.append(f"with Adi.Widget_Styles; use Adi.Widget_Styles;")
    lines.append("")
    lines.append(f"package {package_name} is")
    lines.append("")

    for group_key, group in all_groups.items():
        child_pkg = group_to_child[group_key]
        ada_name = to_ada_identifier(group.name)
        part_items = sorted(
            group.parts.items(),
            key=lambda kv: (0 if kv[0] == "Main_Part" else 1, kv[0])
        )

        for part_kind, _part_group in part_items:
            ws_name = widget_style_const_name(group, part_kind)
            lines.append(f"   {ws_name} : Widget_Style renames {child_pkg}.{ws_name};")

        psa_name = f"{group.bundle}_Part_Styles"
        lines.append(f"   {psa_name} : Part_Style_Array renames {child_pkg}.{psa_name};")
        lines.append("")

    lines.extend(generate_selector_registration_decl())
    lines.append(f"end {package_name};")
    return "\n".join(lines)


def format_diagnostic(diag: CssDiagnostic) -> str:
    pieces = [diag.code]
    if diag.selector:
        pieces.append(f"selector='{diag.selector}'")
    if diag.property_name:
        pieces.append(f"property='{diag.property_name}'")
    if diag.property_value:
        pieces.append(f"value='{diag.property_value}'")
    return f"{diag.message} ({', '.join(pieces)})"


def main():
    parser = argparse.ArgumentParser(
        description="Convert CSS to Ada Widget Styles"
    )
    parser.add_argument("input", help="Input CSS file")
    parser.add_argument("output", help="Output Ada file")
    parser.add_argument(
        "--package-name", "-p",
        default="Generated_Styles",
        help="Ada package name (default: Generated_Styles)"
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Fail if CSS contains unsupported selectors/properties or invalid values",
    )
    parser.add_argument(
        "--properties-package",
        default=None,
        help=(
            "Ada package declaring the widget properties this stylesheet "
            "selects on, e.g. App_Properties. A [severity=\"critical\"] "
            "condition is emitted as "
            "App_Properties.Severity.Value (App_Properties.Critical), so a "
            "name the application never declared is a compile error here "
            "rather than a selector that matches nothing."
        ),
    )

    args = parser.parse_args()

    try:
        assert_property_spec_consistency()
    except RuntimeError as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)
    
    try:
        with open(args.input, 'r') as f:
            css_content = f.read()
    except IOError as e:
        print(f"Error reading input file: {e}", file=sys.stderr)
        sys.exit(1)
    
    stylesheet, diagnostics = parse_stylesheet_with_diagnostics(css_content)
    rules = stylesheet.rules
    for diag in diagnostics:
        print(f"warning: {format_diagnostic(diag)}", file=sys.stderr)

    #  Adi.CSS_Parser refuses the whole sheet over one of these, so a
    #  generated build that dropped the rule and carried on would leave
    #  the two pipelines resolving the same file differently.
    attribute_errors = [d for d in diagnostics if d.code == "attribute-syntax"]
    if attribute_errors:
        for diag in attribute_errors:
            print(f"Error: {format_diagnostic(diag)}", file=sys.stderr)
        sys.exit(1)

    if args.strict and diagnostics:
        print(
            f"Strict mode failed: {len(diagnostics)} CSS diagnostics found",
            file=sys.stderr,
        )
        sys.exit(1)

    if not rules and not stylesheet.root_properties and not stylesheet.custom_properties:
        print("No rules found in CSS file", file=sys.stderr)
        sys.exit(1)
    
    print(f"Parsed {len(rules)} CSS rules")
    
    try:
        groups = group_rules_by_widget(rules)
    except StyleRuleLimitError as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)
    print(
        f"Found {len(groups)} selectors: "
        + ", ".join([f"{g.selector_type}:{g.name}" for g in groups.values()])
    )
    
    for _group_key, group in groups.items():
        widget_name = group.name
        print(f"  {group.selector_type}:{widget_name}:")
        for part_kind, part_group in sorted(group.parts.items()):
            part_desc = "main" if part_kind == "Main_Part" else part_kind
            if part_group.base_rule:
                print(f"    {part_desc} base: {len(part_group.base_rule.properties)} properties")
            for rule in part_group.state_rules:
                print(
                    f"    {part_desc} widget_states={[s.value for s in rule.selector.widget_states]}, "
                    f"widget_negated={[s.value for s in rule.selector.widget_negated_states]}, "
                    f"part_states={[s.value for s in rule.selector.part_states]}, "
                    f"part_negated={[s.value for s in rule.selector.part_negated_states]}"
                )
    
    try:
        ada_code = generate_ada_package(
            stylesheet, groups, args.package_name, args.properties_package
        )
    except PropertyPackageMissing as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)
    try:
        with open(args.output, 'w') as f:
            f.write(ada_code)
    except IOError as e:
        print(f"Error writing output file: {e}", file=sys.stderr)
        sys.exit(1)
    print(f"Generated {args.output}")

    #  The registration procedure needs sequential statements, so the
    #  package gets a body alongside the spec.
    body_path = re.sub(r"\.ads$", ".adb", args.output)
    if body_path == args.output:
        body_path = args.output + ".adb"
    body_code = "\n".join(
        [
            "--  Auto-generated from CSS",
            "--  Do not edit manually",
            "",
            "pragma Ada_2022;",
            "",
            f"package body {args.package_name} is",
            "",
        ]
        + generate_selector_registration_body(groups)
        + [f"end {args.package_name};", ""]
    )
    try:
        with open(body_path, 'w') as f:
            f.write(body_code)
    except IOError as e:
        print(f"Error writing output file: {e}", file=sys.stderr)
        sys.exit(1)
    print(f"Generated {body_path}")


if __name__ == "__main__":
    main()
