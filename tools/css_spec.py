#!/usr/bin/env python3
"""
Shared compile-time CSS support spec for tools/css_to_ada.py.
"""

from dataclasses import dataclass
from typing import Optional


@dataclass(frozen=True)
class PropertySpec:
    canonical_name: str
    validator: str


SUPPORTED_PROPERTIES: dict[str, PropertySpec] = {
    # Colors and backgrounds
    "color": PropertySpec("color", "color"),
    "background-color": PropertySpec("background-color", "color"),
    "background": PropertySpec("background-color", "color"),
    "background-image": PropertySpec("background-image", "url-or-gradient-or-none"),
    # Box model
    "padding": PropertySpec("padding", "box-1-4-length"),
    "padding-top": PropertySpec("padding-top", "length"),
    "padding-block-start": PropertySpec("padding-top", "length"),
    "padding-block-end": PropertySpec("padding-bottom", "length"),
    "padding-inline-start": PropertySpec("padding-left", "length"),
    "padding-inline-end": PropertySpec("padding-right", "length"),
    "padding-block": PropertySpec("padding-block", "length-pair"),
    "padding-inline": PropertySpec("padding-inline", "length-pair"),
    "padding-right": PropertySpec("padding-right", "length"),
    "padding-bottom": PropertySpec("padding-bottom", "length"),
    "padding-left": PropertySpec("padding-left", "length"),
    # Margin is the only box-model group where `auto` is valid.
    "margin": PropertySpec("margin", "box-1-4-margin"),
    "margin-top": PropertySpec("margin-top", "margin-side"),
    # Logical sides, for left-to-right horizontal text.
    "margin-block-start": PropertySpec("margin-top", "margin-side"),
    "margin-block-end": PropertySpec("margin-bottom", "margin-side"),
    "margin-inline-start": PropertySpec("margin-left", "margin-side"),
    "margin-inline-end": PropertySpec("margin-right", "margin-side"),
    "margin-block": PropertySpec("margin-block", "margin-pair"),
    "margin-inline": PropertySpec("margin-inline", "margin-pair"),
    "margin-right": PropertySpec("margin-right", "margin-side"),
    "margin-bottom": PropertySpec("margin-bottom", "margin-side"),
    "margin-left": PropertySpec("margin-left", "margin-side"),
    # Border
    "border": PropertySpec("border", "border-shorthand"),
    "border-top": PropertySpec("border-top", "border-shorthand"),
    "border-right": PropertySpec("border-right", "border-shorthand"),
    "border-bottom": PropertySpec("border-bottom", "border-shorthand"),
    "border-left": PropertySpec("border-left", "border-shorthand"),
    "border-width": PropertySpec("border-width", "line-width-1-4"),
    "border-top-width": PropertySpec("border-top-width", "line-width"),
    "border-right-width": PropertySpec("border-right-width", "line-width"),
    "border-bottom-width": PropertySpec("border-bottom-width", "line-width"),
    "border-left-width": PropertySpec("border-left-width", "line-width"),
    "border-color": PropertySpec("border-color", "color"),
    "border-top-color": PropertySpec("border-top-color", "color"),
    "border-right-color": PropertySpec("border-right-color", "color"),
    "border-bottom-color": PropertySpec("border-bottom-color", "color"),
    "border-left-color": PropertySpec("border-left-color", "color"),
    "border-style": PropertySpec("border-style", "border-style"),
    "border-top-style": PropertySpec("border-top-style", "border-style"),
    "border-right-style": PropertySpec("border-right-style", "border-style"),
    "border-bottom-style": PropertySpec("border-bottom-style", "border-style"),
    "border-left-style": PropertySpec("border-left-style", "border-style"),
    "border-radius": PropertySpec("border-radius", "box-1-4-length"),
    "border-top-left-radius": PropertySpec("border-top-left-radius", "length"),
    "border-top-right-radius": PropertySpec("border-top-right-radius", "length"),
    "border-bottom-right-radius": PropertySpec("border-bottom-right-radius", "length"),
    "border-bottom-left-radius": PropertySpec("border-bottom-left-radius", "length"),
    # Sizing
    "width": PropertySpec("width", "size"),
    "height": PropertySpec("height", "size"),
    "min-width": PropertySpec("min-width", "min-size"),
    "max-width": PropertySpec("max-width", "max-size"),
    "min-height": PropertySpec("min-height", "min-size"),
    "max-height": PropertySpec("max-height", "max-size"),
    # Typography and text flow
    "font-family": PropertySpec("font-family", "font-family"),
    "font": PropertySpec("font", "font-shorthand"),
    "font-size": PropertySpec("font-size", "font-size"),
    "font-weight": PropertySpec("font-weight", "font-weight"),
    "font-style": PropertySpec("font-style", "font-style"),
    "text-align": PropertySpec("text-align", "text-align"),
    "vertical-align": PropertySpec("vertical-align", "vertical-align"),
    "text-decoration": PropertySpec("text-decoration", "text-decoration"),
    "text-decoration-line": PropertySpec("text-decoration", "text-decoration"),
    "white-space": PropertySpec("white-space", "white-space"),
    "direction": PropertySpec("direction", "direction"),
    "unicode-bidi": PropertySpec("unicode-bidi", "unicode-bidi"),
    "text-overflow": PropertySpec("text-overflow", "text-overflow"),
    "text-wrap-mode": PropertySpec("text-wrap-mode", "text-wrap-mode"),
    "line-height": PropertySpec("line-height", "line-height"),
    # Image/list
    "object-fit": PropertySpec("object-fit", "object-fit"),
    "object-position": PropertySpec("object-position", "object-position"),
    "list-style": PropertySpec("list-style", "list-style-shorthand"),
    "list-style-type": PropertySpec("list-style-type", "list-style-type"),
    "list-style-image": PropertySpec("list-style-image", "url-or-none"),
    "list-style-position": PropertySpec("list-style-position", "list-style-position"),
    # Visibility and interaction
    "opacity": PropertySpec("opacity", "number"),
    "overflow": PropertySpec("overflow", "overflow-shorthand"),
    "overflow-x": PropertySpec("overflow-x", "overflow"),
    "overflow-y": PropertySpec("overflow-y", "overflow"),
    "cursor": PropertySpec("cursor", "cursor"),
    "visibility": PropertySpec("visibility", "visibility"),
    # Layout
    "display": PropertySpec("display", "display"),
    # The HTML view's only: a widget stylesheet refuses them.
    "float": PropertySpec("float", "html-only"),
    "clear": PropertySpec("clear", "html-only"),
    "content": PropertySpec("content", "html-only"),
    "background-position": PropertySpec("background-position", "html-only"),
    "background-repeat": PropertySpec("background-repeat", "html-only"),
    "background-size": PropertySpec("background-size", "html-only"),
    "mask-image": PropertySpec("mask-image", "html-only"),
    "mask-size": PropertySpec("mask-size", "html-only"),
    "mask-position": PropertySpec("mask-position", "html-only"),
    "border-collapse": PropertySpec("border-collapse", "html-only"),
    "border-spacing": PropertySpec("border-spacing", "html-only"),
    "caption-side": PropertySpec("caption-side", "html-only"),
    "overflow-wrap": PropertySpec("overflow-wrap", "html-only"),
    "word-wrap": PropertySpec("overflow-wrap", "html-only"),
    "word-break": PropertySpec("overflow-wrap", "html-only"),
    "text-decoration-color": PropertySpec("text-decoration-color", "html-only"),
    "text-decoration-style": PropertySpec("text-decoration-style", "html-only"),
    "text-decoration-thickness": PropertySpec("text-decoration-thickness", "html-only"),
    "z-index": PropertySpec("z-index", "html-only"),
    "transform": PropertySpec("transform", "html-only"),
    "translate": PropertySpec("translate", "html-only"),
    "box-sizing": PropertySpec("box-sizing", "html-only"),
    "position": PropertySpec("position", "position"),
    "top": PropertySpec("top", "inset"),
    "right": PropertySpec("right", "inset"),
    "bottom": PropertySpec("bottom", "inset"),
    "left": PropertySpec("left", "inset"),
    "inset": PropertySpec("inset", "inset-1-4"),
    "flex-direction": PropertySpec("flex-direction", "flex-direction"),
    "flex-wrap": PropertySpec("flex-wrap", "flex-wrap"),
    "flex-flow": PropertySpec("flex-flow", "flex-flow"),
    "justify-content": PropertySpec("justify-content", "justify-content"),
    "align-items": PropertySpec("align-items", "align-items"),
    "align-self": PropertySpec("align-self", "align-self"),
    "align-content": PropertySpec("align-content", "align-content"),
    "justify-items": PropertySpec("justify-items", "justify-items"),
    "justify-self": PropertySpec("justify-self", "justify-self"),
    "place-content": PropertySpec("place-content", "place-content"),
    "place-items": PropertySpec("place-items", "place-items"),
    "place-self": PropertySpec("place-self", "place-self"),
    "gap": PropertySpec("gap", "gap"),
    "row-gap": PropertySpec("row-gap", "length"),
    "column-gap": PropertySpec("column-gap", "length"),
    "grid-gap": PropertySpec("gap", "gap"),
    "grid-row-gap": PropertySpec("row-gap", "length"),
    "grid-column-gap": PropertySpec("column-gap", "length"),
    "flex": PropertySpec("flex", "flex"),
    "flex-grow": PropertySpec("flex-grow", "number-non-negative"),
    "flex-shrink": PropertySpec("flex-shrink", "number-non-negative"),
    "flex-basis": PropertySpec("flex-basis", "flex-basis"),
    "order": PropertySpec("order", "int"),
    "grid": PropertySpec("grid", "grid-tracks"),
    "grid-auto-columns": PropertySpec("grid-auto-columns", "grid-tracks"),
    "grid-auto-flow": PropertySpec("grid-auto-flow", "grid-tracks"),
    "grid-auto-rows": PropertySpec("grid-auto-rows", "grid-tracks"),
    "grid-template-columns": PropertySpec("grid-template-columns", "grid-tracks"),
    "grid-template-rows": PropertySpec("grid-template-rows", "grid-tracks"),
    "grid-column": PropertySpec("grid-column", "grid-placement"),
    "grid-row": PropertySpec("grid-row", "grid-placement"),
    "grid-column-start": PropertySpec("grid-column-start", "grid-line-start"),
    "grid-row-start": PropertySpec("grid-row-start", "grid-line-start"),
    "grid-column-end": PropertySpec("grid-column-end", "grid-column-end"),
    "grid-row-end": PropertySpec("grid-row-end", "grid-row-end"),
    "grid-area": PropertySpec("grid-area", "grid-area"),
    "grid-template": PropertySpec("grid-template", "grid-tracks"),
    "grid-template-areas": PropertySpec("grid-template-areas", "grid-template-areas"),
    # Effects and outline
    "box-shadow": PropertySpec("box-shadow", "box-shadow"),
    "outline": PropertySpec("outline", "outline-shorthand"),
    "outline-width": PropertySpec("outline-width", "line-width"),
    "outline-color": PropertySpec("outline-color", "color"),
    "outline-style": PropertySpec("outline-style", "outline-style"),
    "outline-offset": PropertySpec("outline-offset", "length"),
    "transition": PropertySpec("transition", "transition"),
    # SVG painting (SVG 2 §13)
    "fill": PropertySpec("fill", "paint"),
    "stroke": PropertySpec("stroke", "paint"),
    "stroke-width": PropertySpec("stroke-width", "svg-length-non-negative"),
    "fill-opacity": PropertySpec("fill-opacity", "alpha"),
    "stroke-opacity": PropertySpec("stroke-opacity", "alpha"),
    "fill-rule": PropertySpec("fill-rule", "fill-rule"),
    "stroke-linecap": PropertySpec("stroke-linecap", "stroke-linecap"),
    "stroke-linejoin": PropertySpec("stroke-linejoin", "stroke-linejoin"),
    "stroke-dasharray": PropertySpec("stroke-dasharray", "dasharray"),
    "stroke-dashoffset": PropertySpec("stroke-dashoffset", "svg-length"),
    "stroke-miterlimit": PropertySpec("stroke-miterlimit", "miterlimit"),
}


#  The CSS-wide keywords, which are valid on every property.  `revert`
#  is left out: Adi has one cascade origin, so it would be `initial`
#  under another name, and reading it would claim a cascade Adi has not
#  got.
CSS_WIDE_KEYWORDS = frozenset({"initial", "inherit", "unset"})


#  The colour vocabulary names `inherit` -- Adi.CSS_Styles' Default_Color
#  is that entry -- so a declaration whose grammar reads a colour reads
#  the keyword as one.  Adi.CSS_Parser draws the line at the same
#  declarations, through its Color_Reading table.
COLOR_READING_VALIDATORS = frozenset(
    {"color", "border-shorthand", "outline-shorthand"})


#  The properties a negative length, or line-height's negative number,
#  makes invalid: Adi.CSS_Parser's Non_Negative_Length, the HTML view's
#  mask-size and background-size aside.
NON_NEGATIVE_PROPERTIES = frozenset({
    "padding", "padding-top", "padding-right", "padding-bottom", "padding-left",
    "padding-block", "padding-block-start", "padding-block-end",
    "padding-inline", "padding-inline-start", "padding-inline-end",
    "border", "border-top", "border-right", "border-bottom", "border-left",
    "border-width", "border-top-width", "border-right-width",
    "border-bottom-width", "border-left-width",
    "border-radius", "border-top-left-radius", "border-top-right-radius",
    "border-bottom-right-radius", "border-bottom-left-radius",
    "outline", "outline-width",
    "width", "height", "min-width", "max-width", "min-height", "max-height",
    "gap", "row-gap", "column-gap", "grid-gap", "grid-row-gap", "grid-column-gap",
    "grid", "grid-auto-columns", "grid-auto-rows", "grid-template",
    "grid-template-columns", "grid-template-rows",
    "flex", "flex-basis", "font", "font-size", "line-height",
})

#  Adi.CSS_Styles.Inheritable_Properties by CSS name, and the one
#  shorthand standing over them: where `unset` means `inherit`.
INHERITED_PROPERTIES = frozenset({
    "color",
    "cursor",
    "direction",
    "fill",
    "fill-opacity",
    "fill-rule",
    "font",
    "font-family",
    "font-size",
    "font-style",
    "font-weight",
    "line-height",
    "list-style",
    "list-style-image",
    "list-style-position",
    "list-style-type",
    "stroke",
    "stroke-dasharray",
    "stroke-dashoffset",
    "stroke-linecap",
    "stroke-linejoin",
    "stroke-miterlimit",
    "stroke-opacity",
    "stroke-width",
    "text-align",
    "text-decoration",
    "text-decoration-line",
    "text-overflow",
    "text-wrap-mode",
    "vertical-align",
    "visibility",
    "white-space",
})


#  Laid out by the HTML view only: Adi.CSS_Parser reads them for a
#  document and refuses them in a widget stylesheet, so the generator,
#  which writes widget stylesheets, refuses them whatever their value.
HTML_ONLY_PROPERTIES: frozenset[str] = frozenset(
    name for name, spec in SUPPORTED_PROPERTIES.items() if spec.validator == "html-only")


SUPPORTED_PARTS: dict[str, str] = {
    "main": "Main_Part",
    "label": "Label_Part",
    "text": "Text_Part",
    "cursor": "Cursor_Part",
    "selected": "Selected_Part",
    "icon": "Icon_Part",
    "indicator": "Indicator_Part",
    "scroll": "Scroll_Part",
    "knob": "Knob_Part",
    "scroll-x": "Scroll_X_Part",
    "knob-x": "Knob_X_Part",
    "items": "Items_Part",
    "any": "Any_Part",
    "custom": "Custom_Part",
}


def canonical_property_name(name: str) -> str:
    spec = SUPPORTED_PROPERTIES.get(name.strip().lower())
    return spec.canonical_name if spec is not None else name.strip().lower()


def property_validator(name: str) -> Optional[str]:
    spec = SUPPORTED_PROPERTIES.get(name.strip().lower())
    return spec.validator if spec is not None else None


def is_supported_property(name: str) -> bool:
    return name.strip().lower() in SUPPORTED_PROPERTIES


def all_supported_properties() -> set[str]:
    return set(SUPPORTED_PROPERTIES.keys())


def is_supported_part(name: str) -> bool:
    return name.strip().lower() in SUPPORTED_PARTS


def part_kind(name: str) -> Optional[str]:
    return SUPPORTED_PARTS.get(name.strip().lower())


def all_supported_parts() -> set[str]:
    return set(SUPPORTED_PARTS.keys())


def css_wide_keyword(name: str, value: str) -> Optional[str]:
    """The CSS-wide keyword a declaration names, where its property's
    own grammar leaves the value to be read as one."""
    low = value.strip().lower()
    if low not in CSS_WIDE_KEYWORDS:
        return None
    if low == "inherit" and property_validator(name) in COLOR_READING_VALIDATORS:
        return None
    return low


def clears_to_initial(name: str, value: str) -> bool:
    """Whether the declaration takes its property to its initial value.

    `initial` says so outright, and `unset` says so for a property that
    does not inherit; `unset` on one that does is `inherit`, which Adi
    has no value for.
    """
    keyword = css_wide_keyword(name, value)
    if keyword == "initial":
        return True
    return (keyword == "unset"
            and canonical_property_name(name) not in INHERITED_PROPERTIES)
