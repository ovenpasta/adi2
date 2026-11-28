#!/usr/bin/env python3
"""calc(), min(), max() and clamp() lengths, as Adi.CSS_Calc reads them.

The grammar and its types are src/adi-css_calc.adb's: + - * / over
lengths, percentages and numbers; + and - with white space on both
sides; a product with a number in it; a quotient by a number other than
a literal zero; min/max with one or more arguments of one type;
clamp(MIN, VAL, MAX); at most 256 nodes and 32 levels of nesting. The
result is a length. tests/src/css_calc_test.adb holds the cases both
read, which tools/test_css_to_ada.py runs here too.

Ada's Float is 32 bits: the numbers and the fold here are rounded to it
at each step, so that what this accepts Ada accepts, and what it folds
Ada folds to the same length.
"""

import math
import re
import struct
from typing import Optional

MAX_EXPRESSION_NODES = 256
MAX_DEPTH = 32

_UNITS = ("pix", "px", "dip", "dp", "rem", "em", "ex", "ch")


def viewport_unit(name: str) -> Optional[str]:
    """The viewport unit Adi.CSS_Calc.Viewport_Unit reads name as: vw,
    vh, vmin or vmax, for each of those and vi, vb, also with an s, l
    or d before it (CSS Values 4 6.1.2); None for any other name."""
    base = name[1:] if len(name) > 2 and name[0] in "sld" else name
    return {"vw": "vw", "vi": "vw", "vh": "vh", "vb": "vh",
            "vmin": "vmin", "vmax": "vmax"}.get(base)


#  Adi.CSS_Calc.Absolute_Unit: the px one of each absolute unit holds
#  (CSS Values 4 6.2), as an Ada Float holds it.
_ABSOLUTE_UNITS = {"in": 96.0, "cm": 96.0 / 2.54, "mm": 96.0 / 25.4,
                   "q": 96.0 / 101.6, "pt": 96.0 / 72.0, "pc": 16.0}


def absolute_unit(name: str) -> Optional[float]:
    """The px one of the absolute unit name holds, rounded as an Ada
    Float, or None for any other name."""
    per = _ABSOLUTE_UNITS.get(name)
    return None if per is None else f32(per)


def absolute_px(value: float, name: str) -> Optional[float]:
    """value of the absolute unit name in px, as Ada's Float product
    gives it; None for another unit, or where no Float holds it."""
    per = absolute_unit(name)
    if per is None:
        return None
    px = f32(f32(value) * per)
    return px if math.isfinite(px) else None


_FUNCTIONS = ("calc(", "min(", "max(", "clamp(")
_SPACE = " \t\n\r\f"


class _Refused(Exception):
    pass


def is_math_function(text: str) -> bool:
    t = text.strip(" ").lower()
    return any(t.startswith(f) and len(t) > len(f) for f in _FUNCTIONS) and t.endswith(")")


def f32(x: float) -> float:
    """x as Ada's Float holds it: rounded to 32 bits, past it infinite."""
    if math.isnan(x) or math.isinf(x):
        return x
    try:
        return struct.unpack("f", struct.pack("f", x))[0]
    except OverflowError:
        return math.copysign(math.inf, x)


def parse_math(text: str, number: bool = False):
    """The expression tree Adi.CSS_Calc.Parse builds from text, or None
    where it answers False; with number, the tree of one that is a
    number rather than a length."""
    # Ada's Trim takes blanks alone.
    s = text.strip(" ").lower()
    if not is_math_function(s):
        return None
    state = {"p": 0, "depth": 0}

    def at_end() -> bool:
        return state["p"] >= len(s)

    def ch() -> str:
        return s[state["p"]]

    def skip_space() -> None:
        while not at_end() and ch() in _SPACE:
            state["p"] += 1

    def expect(c: str) -> None:
        skip_space()
        if at_end() or ch() != c:
            raise _Refused()
        state["p"] += 1

    def count(n) -> int:
        if n["kind"] in ("leaf", "number"):
            return 1
        return 1 + count(n["a"]) + count(n["b"])

    # Join in src/adi-css_calc.adb.
    def combine(kind: str, a, b):
        la, lb = a["length"], b["length"]
        if kind in ("add", "sub", "min", "max"):
            if la != lb:
                raise _Refused()
            length = la
        elif kind == "mul":
            if la and lb:
                raise _Refused()
            length = la or lb
        else:  # div
            if lb or (b["kind"] == "number" and b["value"] == 0.0):
                raise _Refused()
            length = la
        if count(a) + count(b) + 1 > MAX_EXPRESSION_NODES:
            raise _Refused()
        return {"kind": kind, "length": length, "a": a, "b": b}

    def dimension():
        start = state["p"]
        m = re.match(r"[+-]?([0-9]+(\.[0-9]+)?|\.[0-9]+)(e[+-]?[0-9]+)?", s[start:])
        if not m:
            raise _Refused()
        state["p"] = start + len(m.group(0))
        value = f32(float(m.group(0)))
        if not math.isfinite(value):
            raise _Refused()
        if not at_end() and ch() == "%":
            state["p"] += 1
            return {"kind": "leaf", "length": True, "value": value, "unit": "%"}
        rest = s[state["p"]:]
        for unit in _UNITS:
            if rest.startswith(unit) and (len(rest) == len(unit)
                                          or not "a" <= rest[len(unit)] <= "z"):
                state["p"] += len(unit)
                if unit in ("ex", "ch"):
                    # Half an em, as Adi.CSS_Parser reads them.
                    return {"kind": "leaf", "length": True, "value": f32(value * 0.5),
                            "unit": "em"}
                return {"kind": "leaf", "length": True, "value": value,
                        "unit": "dip" if unit == "dp" else unit}
        if not at_end() and "a" <= ch() <= "z":
            name = re.match(r"[a-z]+", rest).group(0)
            if absolute_unit(name) is not None:
                px = absolute_px(value, name)
                if px is None:
                    raise _Refused()
                state["p"] += len(name)
                return {"kind": "leaf", "length": True, "value": px, "unit": "px"}
            unit = viewport_unit(name)
            if unit is None:
                raise _Refused()
            state["p"] += len(name)
            return {"kind": "leaf", "length": True, "value": value, "unit": unit}
        return {"kind": "number", "length": False, "value": value}

    def value():
        skip_space()
        if at_end():
            raise _Refused()
        c = ch()
        if c != "(" and not "a" <= c <= "z":
            return dimension()
        state["depth"] += 1
        if state["depth"] > MAX_DEPTH:
            raise _Refused()
        if c == "(":
            state["p"] += 1
            result = sum_()
        else:
            name = re.match(r"[a-z]+", s[state["p"]:]).group(0)
            state["p"] += len(name)
            if at_end() or ch() != "(":
                raise _Refused()
            state["p"] += 1
            if name == "calc":
                result = sum_()
            elif name in ("min", "max"):
                result = sum_()
                while True:
                    skip_space()
                    if at_end() or ch() != ",":
                        break
                    state["p"] += 1
                    result = combine(name, result, sum_())
            elif name == "clamp":
                low = sum_()
                expect(",")
                mid = sum_()
                expect(",")
                result = combine("max", low, combine("min", mid, sum_()))
            else:
                raise _Refused()
        expect(")")
        state["depth"] -= 1
        return result

    def product():
        result = value()
        while True:
            before = state["p"]
            skip_space()
            if at_end() or ch() not in "*/":
                state["p"] = before
                return result
            kind = "mul" if ch() == "*" else "div"
            state["p"] += 1
            result = combine(kind, result, value())

    def sum_():
        result = product()
        while True:
            if at_end() or ch() not in _SPACE:
                return result
            skip_space()
            if at_end() or ch() not in "+-":
                return result
            if state["p"] == len(s) - 1 or s[state["p"] + 1] not in _SPACE:
                raise _Refused()
            kind = "add" if ch() == "+" else "sub"
            state["p"] += 1
            result = combine(kind, result, product())

    try:
        root = value()
        skip_space()
        if not at_end() or root["length"] == number:
            return None
    except _Refused:
        return None
    try:
        _fold(root)
    except _Refused:
        return None
    return root


def is_valid_math_length(text: str) -> bool:
    """True when Adi.CSS_Calc.Parse reads text as a length."""
    return parse_math(text) is not None


def _units_in(coefficients) -> int:
    return sum(1 for c in coefficients.values() if c != 0.0)


def _r(x: float) -> float:
    """x in 32 bits; an overflow raises, as the Ada build checks it."""
    v = f32(x)
    if math.isinf(v):
        raise _Refused()
    return v


def _fold(n):
    """(coefficients by unit, number) for an expression that sums lengths
    in units scaled by numbers, None for one that does not: Fold in
    src/adi-css_calc.adb, in 32 bits, a division by zero being zero.
    Every node is folded, and an overflow anywhere refuses the whole."""
    kind = n["kind"]
    if kind == "leaf":
        return ({n["unit"]: n["value"]}, 0.0)
    if kind == "number":
        return ({}, n["value"])
    a, b = _fold(n["a"]), _fold(n["b"])
    if a is None or b is None:
        return None
    (ca, na), (cb, nb) = a, b
    units = set(ca) | set(cb)
    if kind in ("add", "sub"):
        sign = -1.0 if kind == "sub" else 1.0
        return ({u: _r(ca.get(u, 0.0) + sign * cb.get(u, 0.0)) for u in units},
                _r(na + sign * nb))
    if kind == "mul":
        if n["a"]["length"]:
            return ({u: _r(c * nb) for u, c in ca.items()}, 0.0)
        if n["b"]["length"]:
            return ({u: _r(c * na) for u, c in cb.items()}, 0.0)
        return ({}, _r(na * nb))
    if kind == "div":
        if nb == 0.0:
            return ({}, 0.0)
        return ({u: _r(c / nb) for u, c in ca.items()}, _r(na / nb))
    pick = min if kind == "min" else max
    if not n["length"]:
        return ({}, pick(na, nb))
    if sum(1 for u in units if _r(abs(ca.get(u, 0.0)) + abs(cb.get(u, 0.0))) != 0.0) > 1:
        return None
    return ({u: pick(ca.get(u, 0.0), cb.get(u, 0.0)) for u in units}, 0.0)


def parse_number(text: str) -> Optional[float]:
    """Adi.CSS_Calc.Parse_Number: the value of a math function that is
    a number rather than a length, in 32 bits; None otherwise and for an
    overflow."""
    root = parse_math(text, number=True)
    return None if root is None else _fold(root)[1]


_ADA_UNITS = {"px": "Px", "pix": "Pix", "dip": "Dip", "em": "Em", "rem": "Root_Em",
              "%": "Pct", "vw": "Vw", "vh": "Vh", "vmin": "Vmin", "vmax": "Vmax"}


def ada_real(v: float) -> str:
    """The shortest Ada real literal that reads back as Float v."""
    if v == int(v) and abs(v) < 1e7:
        return f"{int(v)}.0"
    for digits in range(1, 10):
        text = f"{v:.{digits}g}"
        if f32(float(text)) == v:
            break
    mantissa, _, exponent = text.partition("e")
    if "." not in mantissa:
        mantissa += ".0"
    return f"{mantissa}E{int(exponent):+d}" if exponent else mantissa


def _ada(n) -> str:
    kind = n["kind"]
    if kind == "leaf":
        return f"(+{_ADA_UNITS[n['unit']]} ({ada_real(n['value'])}))"
    if kind == "number":
        return f"Num ({ada_real(n['value'])})"
    a, b = _ada(n["a"]), _ada(n["b"])
    if kind in ("min", "max"):
        return f"{kind.capitalize()} ({a}, {b})"
    op = {"add": "+", "sub": "-", "mul": "*", "div": "/"}[kind]
    return f"({a} {op} {b})"


def to_ada(text: str) -> Optional[tuple[str, float, str]]:
    """What Adi.CSS_Calc makes of text, in Ada: ("length", amount, unit)
    for one that folds to a length in one unit, ("calc", 0.0, code) for
    one kept as an expression, code being the Adi.CSS_Calc.Expr that
    builds it; None where Parse answers False."""
    root = parse_math(text)
    if root is None:
        return None
    folded = _fold(root)
    if folded is not None and _units_in(folded[0]) <= 1:
        for unit, c in folded[0].items():
            if c != 0.0:
                return ("length", c, _ADA_UNITS[unit])
        return ("length", 0.0, "Px")
    return ("calc", 0.0, _ada(root))
