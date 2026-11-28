"""The <color> grammar of CSS Color 4 and color-mix() of CSS Color 5,
converted to sRGB as parsed: the mirror of src/adi-css_color.adb.

Both compute in IEEE doubles with the same constants, in the same
order. The Ada body calls libm's pow, sin, cos, atan2 and sqrt; Python's
math module must answer as libm does to the last bit for the two to
round alike, which holds where Python is built on the same libm (CPython
calls it for these functions). parse() answers what
Adi.CSS_Color.Parse stores: ("named", name), ("rgb", r, g, b) or
("rgba", r, g, b, alpha), or None where it answers False.
"""

import math

from css_calc import is_math_function, parse_number as calc_number

# Limits: Adi.CSS_Color.Max_Mix_Depth, Max_Color_Length and
# Max_Component.
MAX_MIX_DEPTH = 16
MAX_COLOR_LENGTH = 4096
MAX_COMPONENT = 1.0e6

# Steps the gamut-mapping search takes at most.
_MAX_MAP_STEPS = 64

_SPACES = ("srgb", "srgb-linear", "hsl", "hwb", "lab", "lch", "oklab", "oklch",
           "xyz-d50", "xyz-d65")
_POLAR = ("hsl", "hwb", "lch", "oklch")
_RGB_FAMILY = ("srgb", "srgb-linear", "hsl", "hwb")

# Analogous components (CSS Color 4 §13.4), by space.
_CATEGORIES = {
    "srgb": ("red", "green", "blue"),
    "srgb-linear": ("red", "green", "blue"),
    "xyz-d50": ("red", "green", "blue"),
    "xyz-d65": ("red", "green", "blue"),
    "hsl": ("hue", "colorfulness", "lightness"),
    "hwb": ("hue", None, None),
    "lab": ("lightness", "opp_a", "opp_b"),
    "oklab": ("lightness", "opp_a", "opp_b"),
    "lch": ("lightness", "colorfulness", "hue"),
    "oklch": ("lightness", "colorfulness", "hue"),
}

_HUE_INDEX = {"hsl": 0, "hwb": 0, "lch": 2, "oklch": 2}

_PI = 3.141592653589793

_D50 = (0.9642956764295677, 1.0, 0.8251046025104602)
_EPSILON = 0.008856451679035631  # 216/24389
_KAPPA = 903.2962962962963       # 24389/27

_LIN_TO_XYZ = ((0.4123907992659595, 0.35758433938387796, 0.1804807884018343),
               (0.21263900587151036, 0.7151686787677559, 0.07219231536073371),
               (0.01933081871559185, 0.11919477979462599, 0.9505321522496606))
_XYZ_TO_LIN = ((3.2409699419045213, -1.5373831775700935, -0.4986107602930033),
               (-0.9692436362808798, 1.8759675015077206, 0.04155505740717561),
               (0.05563007969699361, -0.20397695888897657, 1.0569715142428786))
_D65_TO_D50 = ((1.0479297925449969, 0.022946870601609652, -0.05019226628920524),
               (0.02962780877005599, 0.9904344267538799, -0.017073799063418826),
               (-0.009243040646204504, 0.015055191490298152, 0.7518742814281371))
_D50_TO_D65 = ((0.955473421488075, -0.02309845494876471, 0.06325924320057072),
               (-0.0283697093338637, 1.0099953980813041, 0.021041441191917323),
               (0.012314014864481998, -0.020507649298898964, 1.330365926242124))
_XYZ_TO_LMS = ((0.819022437996703, 0.3619062600528904, -0.1288737815209879),
               (0.0329836539323885, 0.9292868615863434, 0.0361446663506424),
               (0.0481771893596242, 0.2642395317527308, 0.6335478284694309))
_LMS_TO_OKLAB = ((0.210454268309314, 0.7936177747023054, -0.0040720430116193),
                 (1.9779985324311684, -2.42859224204858, 0.450593709617411),
                 (0.0259040424655478, 0.7827717124575296, -0.8086757549230774))
_LMS_TO_XYZ = ((1.2268798758459243, -0.5578149944602171, 0.2813910456659647),
               (-0.0405757452148008, 1.112286803280317, -0.0717110580655164),
               (-0.0763729366746601, -0.4214933324022432, 1.5869240198367816))
_OKLAB_TO_LMS = ((1.0, 0.3963377773761749, 0.2158037573099136),
                 (1.0, -0.1055613458156586, -0.0638541728258133),
                 (1.0, -0.0894841775298119, -1.2914855480194092))

_ONE_THIRD = 0.3333333333333333
_INV_GAMMA = 0.4166666666666667  # 1/2.4

# CSS Color 4 §13.2.
_JND = 0.02
_MAP_EPSILON = 0.0001

_SPACE_CHARS = " \t\n\r\f"
_ASCII_LOWER = str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz")


class _Color:
    __slots__ = ("space", "c", "alpha", "missing", "alpha_written")

    def __init__(self, space, c, alpha=1.0, missing=None, alpha_written=False):
        self.space = space
        self.c = list(c)
        self.alpha = alpha
        self.missing = list(missing) if missing else [False] * 4
        self.alpha_written = alpha_written


# ---------------------------------------------------------------------
# Arithmetic, as the Ada body writes it
# ---------------------------------------------------------------------

def _mul(m, v):
    return [m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
            m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
            m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2]]


def _cbrt(x):
    if x < 0.0:
        return -math.pow(-x, _ONE_THIRD)
    return math.pow(x, _ONE_THIRD)


def _hue_mod(h):
    r = h - 360.0 * math.floor(h / 360.0)
    return 0.0 if r >= 360.0 else r


def _lin(v):
    a = -v if v < 0.0 else v
    if a <= 0.04045:
        r = a / 12.92
    else:
        r = math.pow((a + 0.055) / 1.055, 2.4)
    return -r if v < 0.0 else r


def _gam(v):
    a = -v if v < 0.0 else v
    if a > 0.0031308:
        r = 1.055 * math.pow(a, _INV_GAMMA) - 0.055
    else:
        r = 12.92 * a
    return -r if v < 0.0 else r


def _hsl_to_rgb(h, s, l):
    h = _hue_mod(h)
    s = s / 100.0
    l = l / 100.0

    def f(n):
        k = n + h / 30.0
        k = k - 12.0 * math.floor(k / 12.0)
        a = s * (l if l < 1.0 - l else 1.0 - l)
        m = k - 3.0
        if 9.0 - k < m:
            m = 9.0 - k
        if 1.0 < m:
            m = 1.0
        if m < -1.0:
            m = -1.0
        return l - a * m

    return [f(0.0), f(8.0), f(4.0)]


def _rgb_to_hsl(rgb):
    r, g, b = rgb
    mx = r
    if g > mx:
        mx = g
    if b > mx:
        mx = b
    mn = r
    if g < mn:
        mn = g
    if b < mn:
        mn = b
    hue = 0.0
    sat = 0.0
    light = (mn + mx) / 2.0
    d = mx - mn
    if d != 0.0:
        if light == 0.0 or light == 1.0:
            sat = 0.0
        else:
            sat = (mx - light) / (light if light < 1.0 - light else 1.0 - light)
        if mx == r:
            hue = (g - b) / d + (6.0 if g < b else 0.0)
        elif mx == g:
            hue = (b - r) / d + 2.0
        else:
            hue = (r - g) / d + 4.0
        hue = hue * 60.0
    if sat < 0.0:
        hue = hue + 180.0
        sat = -sat
    if hue >= 360.0:
        hue = hue - 360.0
    return [hue, sat * 100.0, light * 100.0]


def _hwb_to_rgb(h, w, b):
    w = w / 100.0
    b = b / 100.0
    if w + b >= 1.0:
        gray = w / (w + b)
        return [gray, gray, gray]
    rgb = _hsl_to_rgb(h, 100.0, 50.0)
    return [v * (1.0 - w - b) + w for v in rgb]


def _rgb_to_hwb(rgb):
    hsl = _rgb_to_hsl(rgb)
    r, g, b = rgb
    white = r
    if g < white:
        white = g
    if b < white:
        white = b
    mx = r
    if g > mx:
        mx = g
    if b > mx:
        mx = b
    return [hsl[0], white * 100.0, (1.0 - mx) * 100.0]


def _lab_to_xyz50(lab):
    f1 = (lab[0] + 16.0) / 116.0
    f0 = lab[1] / 500.0 + f1
    f2 = f1 - lab[2] / 200.0
    x = f0 * f0 * f0
    if not x > _EPSILON:
        x = (116.0 * f0 - 16.0) / _KAPPA
    if lab[0] > _KAPPA * _EPSILON:
        y = f1 * f1 * f1
    else:
        y = lab[0] / _KAPPA
    z = f2 * f2 * f2
    if not z > _EPSILON:
        z = (116.0 * f2 - 16.0) / _KAPPA
    return [x * _D50[0], y * _D50[1], z * _D50[2]]


def _xyz50_to_lab(xyz):
    f = []
    for i in range(3):
        v = xyz[i] / _D50[i]
        f.append(_cbrt(v) if v > _EPSILON else (_KAPPA * v + 16.0) / 116.0)
    return [116.0 * f[1] - 16.0, 500.0 * (f[0] - f[1]), 200.0 * (f[1] - f[2])]


def _oklab_to_xyz(lab):
    lms = _mul(_OKLAB_TO_LMS, lab)
    return _mul(_LMS_TO_XYZ, [v * v * v for v in lms])


def _xyz_to_oklab(xyz):
    lms = _mul(_XYZ_TO_LMS, xyz)
    return _mul(_LMS_TO_OKLAB, [_cbrt(v) for v in lms])


def _to_polar(lab):
    c = math.sqrt(lab[1] * lab[1] + lab[2] * lab[2])
    h = math.atan2(lab[2], lab[1]) * 180.0 / _PI
    if h < 0.0:
        h = h + 360.0
    return [lab[0], c, h]


def _from_polar(lch):
    r = lch[2] * _PI / 180.0
    return [lch[0], lch[1] * math.cos(r), lch[1] * math.sin(r)]


def _to_rgb01(space, v):
    if space == "srgb":
        return [v[0] / 255.0, v[1] / 255.0, v[2] / 255.0]
    if space == "srgb-linear":
        return [_gam(v[0]), _gam(v[1]), _gam(v[2])]
    if space == "hsl":
        return _hsl_to_rgb(v[0], v[1], v[2])
    return _hwb_to_rgb(v[0], v[1], v[2])


def _from_rgb01(space, rgb):
    if space == "srgb":
        return [rgb[0] * 255.0, rgb[1] * 255.0, rgb[2] * 255.0]
    if space == "srgb-linear":
        return [_lin(rgb[0]), _lin(rgb[1]), _lin(rgb[2])]
    if space == "hsl":
        return _rgb_to_hsl(rgb)
    return _rgb_to_hwb(rgb)


def _to_xyz65(space, v):
    if space == "srgb-linear":
        return _mul(_LIN_TO_XYZ, v)
    if space in _RGB_FAMILY:
        rgb = _to_rgb01(space, v)
        return _mul(_LIN_TO_XYZ, [_lin(rgb[0]), _lin(rgb[1]), _lin(rgb[2])])
    if space == "lab":
        return _mul(_D50_TO_D65, _lab_to_xyz50(v))
    if space == "lch":
        return _mul(_D50_TO_D65, _lab_to_xyz50(_from_polar(v)))
    if space == "oklab":
        return _oklab_to_xyz(v)
    if space == "oklch":
        return _oklab_to_xyz(_from_polar(v))
    if space == "xyz-d50":
        return _mul(_D50_TO_D65, v)
    return list(v)


def _from_xyz65(space, xyz):
    if space == "srgb-linear":
        return _mul(_XYZ_TO_LIN, xyz)
    if space in _RGB_FAMILY:
        lin = _mul(_XYZ_TO_LIN, xyz)
        return _from_rgb01(space, [_gam(lin[0]), _gam(lin[1]), _gam(lin[2])])
    if space == "lab":
        return _xyz50_to_lab(_mul(_D65_TO_D50, xyz))
    if space == "lch":
        return _to_polar(_xyz50_to_lab(_mul(_D65_TO_D50, xyz)))
    if space == "oklab":
        return _xyz_to_oklab(xyz)
    if space == "oklch":
        return _to_polar(_xyz_to_oklab(xyz))
    if space == "xyz-d50":
        return _mul(_D65_TO_D50, xyz)
    return list(xyz)


def _convert(src, dst, v):
    if src == dst:
        return list(v)
    if src in _RGB_FAMILY and dst in _RGB_FAMILY:
        return _from_rgb01(dst, _to_rgb01(src, v))
    for rect, polar in (("lab", "lch"), ("oklab", "oklch")):
        if src in (rect, polar) and dst in (rect, polar):
            lab = list(v) if src == rect else _from_polar(v)
            return lab if dst == rect else _to_polar(lab)
    return _from_xyz65(dst, _to_xyz65(src, v))


def _powerless(space, v):
    """A powerless hue, by the epsilons of CSS Color 4 §7-§9."""
    if space == "hsl":
        return abs(v[1]) <= 0.001
    if space == "hwb":
        return v[1] + v[2] >= 99.999
    if space == "lch":
        return v[1] <= 0.0015
    if space == "oklch":
        return v[1] <= 0.000004
    return False


def _to_space(col, space):
    """col in space for interpolation (CSS Color 4 §13): missing
    components carried to the analogous ones, and a hue the conversion
    leaves powerless missing (§4.4.1). In its own space a colour is as
    written: a powerless component written acts as normal."""
    if col.space == space:
        return _Color(space, col.c, col.alpha, col.missing, col.alpha_written)
    vals = [0.0 if col.missing[i] else col.c[i] for i in range(3)]
    out = _convert(col.space, space, vals)
    missing = [False, False, False, col.missing[3]]
    for j in range(3):
        cat = _CATEGORIES[space][j]
        if cat is not None:
            for i in range(3):
                if col.missing[i] and _CATEGORIES[col.space][i] == cat:
                    missing[j] = True
    if space in _POLAR and _powerless(space, out):
        missing[_HUE_INDEX[space]] = True
    return _Color(space, out, col.alpha, missing, col.alpha_written)


# ---------------------------------------------------------------------
# To sRGB
# ---------------------------------------------------------------------

def _in_gamut(rgb):
    return all(0.0 <= v <= 1.0 for v in rgb)


def _clip(v):
    if v >= 1.0:
        return 1.0
    if v >= 0.0:
        return v
    return 0.0


def _oklch_to_rgb01(lch):
    lin = _mul(_XYZ_TO_LIN, _oklab_to_xyz(_from_polar(lch)))
    return [_gam(lin[0]), _gam(lin[1]), _gam(lin[2])]


def _delta_eok(rgb, lch):
    a = _xyz_to_oklab(_mul(_LIN_TO_XYZ, [_lin(rgb[0]), _lin(rgb[1]), _lin(rgb[2])]))
    b = _from_polar(lch)
    d0 = a[0] - b[0]
    d1 = a[1] - b[1]
    d2 = a[2] - b[2]
    return math.sqrt(d0 * d0 + d1 * d1 + d2 * d2)


def _gamut_map(space, v):
    """The CSS gamut-mapping algorithm (CSS Color 4 §13.2) into sRGB,
    0 to 1."""
    origin = _convert(space, "oklch", v)
    if origin[0] >= 1.0:
        return [1.0, 1.0, 1.0]
    if not origin[0] > 0.0:
        return [0.0, 0.0, 0.0]
    lin = _mul(_XYZ_TO_LIN, _to_xyz65(space, v))
    direct = [_gam(lin[0]), _gam(lin[1]), _gam(lin[2])]
    if _in_gamut(direct):
        return direct
    current = list(origin)
    clipped = [_clip(x) for x in _oklch_to_rgb01(current)]
    if _delta_eok(clipped, current) < _JND:
        return clipped
    lo = 0.0
    hi = origin[1]
    lo_in_gamut = True
    for _ in range(_MAX_MAP_STEPS):
        if not hi - lo > _MAP_EPSILON:
            break
        chroma = (lo + hi) / 2.0
        current[1] = chroma
        rgb = _oklch_to_rgb01(current)
        if lo_in_gamut and _in_gamut(rgb):
            lo = chroma
            continue
        clipped = [_clip(x) for x in rgb]
        e = _delta_eok(clipped, current)
        if e < _JND:
            if _JND - e < _MAP_EPSILON:
                return clipped
            lo_in_gamut = False
            lo = chroma
        else:
            hi = chroma
    return clipped


def _byte(x):
    if not x >= 0.0:
        return 0
    if x >= 255.0:
        return 255
    return int(math.floor(x + 0.5))


def _to_value(col):
    vals = [0.0 if col.missing[i] else col.c[i] for i in range(3)]
    alpha = 0.0 if col.missing[3] else _clip(col.alpha)
    if col.space == "srgb":
        rgb = [_byte(vals[0]), _byte(vals[1]), _byte(vals[2])]
    else:
        if col.space in _RGB_FAMILY:
            out = [_clip(x) for x in _to_rgb01(col.space, vals)]
        else:
            out = _gamut_map(col.space, vals)
        rgb = [_byte(out[0] * 255.0), _byte(out[1] * 255.0), _byte(out[2] * 255.0)]
    if col.alpha_written or alpha < 1.0:
        return ("rgba", rgb[0], rgb[1], rgb[2], alpha)
    return ("rgb", rgb[0], rgb[1], rgb[2])


# ---------------------------------------------------------------------
# Reading
# ---------------------------------------------------------------------

def _number(t):
    """A CSS <number>, the whole of t, clamped to MAX_COMPONENT."""
    p = 0
    n = len(t)
    if p < n and t[p] in "+-":
        p += 1
    ints = 0
    while p < n and t[p].isascii() and t[p].isdigit():
        p += 1
        ints += 1
    fracs = 0
    if p < n and t[p] == ".":
        p += 1
        while p < n and t[p].isascii() and t[p].isdigit():
            p += 1
            fracs += 1
        if fracs == 0:
            return None
    if ints + fracs == 0:
        return None
    if p < n and t[p] in "eE":
        p += 1
        if p < n and t[p] in "+-":
            p += 1
        if not (p < n and t[p].isascii() and t[p].isdigit()):
            return None
        while p < n and t[p].isascii() and t[p].isdigit():
            p += 1
    if p != n:
        return None
    v = float(t)
    if not math.isfinite(v):
        v = -MAX_COMPONENT if t[0] == "-" else MAX_COMPONENT
    return _limit(v)


def _limit(v):
    if v > MAX_COMPONENT:
        return MAX_COMPONENT
    if v < -MAX_COMPONENT:
        return -MAX_COMPONENT
    return v


def _classify(t):
    """(kind, value) for a component: none, number, percent or angle
    (in degrees); None for anything else."""
    if t == "none":
        return ("none", 0.0)
    if is_math_function(t):
        v = calc_number(t)
        if v is None:
            return None
        return ("number", _limit(v))
    if t.endswith("%"):
        v = _number(t[:-1])
        return None if v is None else ("percent", v)
    v = _number(t)
    if v is not None:
        return ("number", v)
    for unit, scale in (("deg", 1.0), ("grad", 0.9), ("rad", 180.0 / _PI), ("turn", 360.0)):
        if t.endswith(unit):
            v = _number(t[:-len(unit)])
            if v is not None:
                return ("angle", _limit(v * scale))
    return None


def _items(args):
    """args split at the top level: values, "," and "/"; None where
    the parentheses do not balance."""
    out = []
    i = 0
    n = len(args)
    while i < n:
        ch = args[i]
        if ch in _SPACE_CHARS:
            i += 1
        elif ch == "," or ch == "/":
            out.append(ch)
            i += 1
        else:
            start = i
            depth = 0
            while i < n:
                ch = args[i]
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    if depth == 0:
                        return None
                    depth -= 1
                elif depth == 0 and (ch in _SPACE_CHARS or ch in ",/"):
                    break
                i += 1
            if depth != 0:
                return None
            out.append(("v", args[start:i]))
    return out


def _components(args, legacy_allowed):
    """(legacy, [three tokens], alpha token or None), or None."""
    items = _items(args)
    if items is None:
        return None
    if "," in items:
        if not legacy_allowed or "/" in items or len(items) not in (5, 7):
            return None
        for k, it in enumerate(items):
            if (k % 2 == 1) != (it == ","):
                return None
        vals = [it[1] for it in items[0::2]]
        return (True, vals[:3], vals[3] if len(vals) == 4 else None)
    if len(items) == 3 and all(it not in (",", "/") for it in items):
        return (False, [it[1] for it in items], None)
    if (len(items) == 5 and items[3] == "/"
            and all(items[k] not in (",", "/") for k in (0, 1, 2, 4))):
        return (False, [it[1] for it in items[:3]], items[4][1])
    return None


def _alpha(tok, legacy):
    """(alpha, missing), or None."""
    k = _classify(tok)
    if k is None:
        return None
    kind, v = k
    if kind == "none" and not legacy:
        return (0.0, True)
    if kind == "number":
        return (_clip(v), False)
    if kind == "percent":
        return (_clip(v / 100.0), False)
    return None


def _read(name, args):
    if name in ("rgb", "rgba"):
        parts = _components(args, True)
        if parts is None:
            return None
        legacy, toks, alpha_tok = parts
        kinds = [_classify(t) for t in toks]
        if None in kinds:
            return None
        if legacy and not (all(k[0] == "number" for k in kinds)
                           or all(k[0] == "percent" for k in kinds)):
            return None
        c = []
        missing = [False] * 4
        for i, (kind, v) in enumerate(kinds):
            if kind == "none" and not legacy:
                missing[i] = True
                c.append(0.0)
            elif kind == "number":
                c.append(v)
            elif kind == "percent":
                c.append(v * 255.0 / 100.0)
            else:
                return None
            if c[i] > 255.0:
                c[i] = 255.0
            elif c[i] < 0.0:
                c[i] = 0.0
        return _with_alpha(_Color("srgb", c, 1.0, missing), alpha_tok, legacy)

    if name in ("hsl", "hsla", "hwb"):
        parts = _components(args, name != "hwb")
        if parts is None:
            return None
        legacy, toks, alpha_tok = parts
        kinds = [_classify(t) for t in toks]
        if None in kinds:
            return None
        c = []
        missing = [False] * 4
        for i, (kind, v) in enumerate(kinds):
            if kind == "none" and not legacy:
                missing[i] = True
                v = 0.0
            elif i == 0:
                if kind not in ("number", "angle"):
                    return None
            elif legacy:
                if kind != "percent":
                    return None
            elif kind not in ("number", "percent"):
                return None
            c.append(v)
        if name != "hwb" and c[1] < 0.0:
            c[1] = 0.0
        return _with_alpha(_Color("hwb" if name == "hwb" else "hsl", c, 1.0, missing),
                           alpha_tok, legacy)

    if name in ("lab", "lch", "oklab", "oklch"):
        parts = _components(args, False)
        if parts is None:
            return None
        _, toks, alpha_tok = parts
        kinds = [_classify(t) for t in toks]
        if None in kinds:
            return None
        ok = name.startswith("ok")
        l_max = 1.0 if ok else 100.0
        # What 100% is: of L, of a and b or C.
        l_pct = 0.01 if ok else 1.0
        ab_pct = (0.004 if ok else 1.25) if name.endswith("lab") else (0.004 if ok else 1.5)
        c = []
        missing = [False] * 4
        polar = name.endswith("lch")
        for i, (kind, v) in enumerate(kinds):
            if kind == "none":
                missing[i] = True
                v = 0.0
            elif polar and i == 2:
                if kind not in ("number", "angle"):
                    return None
            elif kind == "percent":
                v = v * (l_pct if i == 0 else ab_pct)
            elif kind != "number":
                return None
            c.append(v)
        if c[0] > l_max:
            c[0] = l_max
        elif c[0] < 0.0:
            c[0] = 0.0
        if polar and c[1] < 0.0:
            c[1] = 0.0
        return _with_alpha(_Color(name, c, 1.0, missing), alpha_tok, False)
    return None


def _with_alpha(col, tok, legacy):
    if tok is None:
        return col
    a = _alpha(tok, legacy)
    if a is None:
        return None
    col.alpha, col.missing[3] = a
    col.alpha_written = True
    return col


def _split_commas(args):
    parts = []
    depth = 0
    start = 0
    for i, ch in enumerate(args):
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append(args[start:i])
            start = i + 1
    parts.append(args[start:])
    return parts


def _words(text):
    items = _items(text)
    if items is None or any(it in (",", "/") for it in items):
        return None
    return [it[1] for it in items]


def _mix(args, depth):
    parts = _split_commas(args)
    if len(parts) != 3:
        return None
    method = _words(parts[0])
    if method is None or len(method) not in (2, 4) or method[0] != "in" \
            or method[1] not in _SPACES + ("xyz",):
        return None
    space = "xyz-d65" if method[1] == "xyz" else method[1]
    hue_method = "shorter"
    if len(method) == 4:
        if space not in _POLAR or method[3] != "hue" \
                or method[2] not in ("shorter", "longer", "increasing", "decreasing"):
            return None
        hue_method = method[2]

    cols = []
    pcts = []
    for part in parts[1:]:
        words = _words(part)
        if words is None or len(words) not in (1, 2):
            return None
        col = None
        pct = None
        for w in words:
            if w.endswith("%") and not is_math_function(w):
                v = _number(w[:-1])
                if v is None or pct is not None or not 0.0 <= v <= 100.0:
                    return None
                pct = v
            elif col is None:
                col = _parse_nested(w, depth + 1)
                if col is None:
                    return None
            else:
                return None
        if col is None:
            return None
        cols.append(col)
        pcts.append(pct)

    p1, p2 = pcts
    if p1 is None and p2 is None:
        p1 = p2 = 50.0
    elif p2 is None:
        p2 = 100.0 - p1
    elif p1 is None:
        p1 = 100.0 - p2
    total = p1 + p2
    if total == 0.0:
        return None
    mult = total / 100.0 if total < 100.0 else 1.0
    p1 = p1 / total
    p2 = p2 / total

    a = _to_space(cols[0], space)
    b = _to_space(cols[1], space)
    for i in range(4):
        av = a.alpha if i == 3 else a.c[i]
        bv = b.alpha if i == 3 else b.c[i]
        if a.missing[i] and not b.missing[i]:
            av = bv
        elif b.missing[i] and not a.missing[i]:
            bv = av
        if i == 3:
            a.alpha, b.alpha = av, bv
        else:
            a.c[i], b.c[i] = av, bv
    missing = [a.missing[i] and b.missing[i] for i in range(4)]

    hue = _HUE_INDEX.get(space)
    if hue is not None and not missing[hue]:
        t1 = _hue_mod(a.c[hue])
        t2 = _hue_mod(b.c[hue])
        d = t2 - t1
        if hue_method == "shorter":
            if d > 180.0:
                t1 += 360.0
            elif d < -180.0:
                t2 += 360.0
        elif hue_method == "longer":
            if 0.0 < d < 180.0:
                t1 += 360.0
            elif -180.0 < d <= 0.0:
                t2 += 360.0
        elif hue_method == "increasing":
            if d < 0.0:
                t2 += 360.0
        elif 0.0 < d:
            t1 += 360.0
        a.c[hue], b.c[hue] = t1, t2

    aa = 1.0 if missing[3] else a.alpha
    ba = 1.0 if missing[3] else b.alpha
    alpha = aa * p1 + ba * p2
    c = []
    for i in range(3):
        if i == hue:
            c.append(_hue_mod(a.c[i] * p1 + b.c[i] * p2))
        else:
            v = a.c[i] * aa * p1 + b.c[i] * ba * p2
            c.append(v / alpha if alpha != 0.0 else v)
    return _Color(space, c, alpha * mult, missing)


def _hex(t):
    digits = t[1:]
    if len(digits) not in (3, 4, 6, 8) or any(ch not in "0123456789abcdef" for ch in digits):
        return None
    if len(digits) <= 4:
        vals = [int(ch, 16) * 17 for ch in digits]
    else:
        vals = [int(digits[k:k + 2], 16) for k in range(0, len(digits), 2)]
    col = _Color("srgb", [float(v) for v in vals[:3]])
    if len(vals) == 4:
        col.alpha = vals[3] / 255.0
        col.alpha_written = True
    return col


def _function(t):
    """(name, args) for name(args) whose parenthesis closes at the end."""
    open_at = t.find("(")
    if open_at <= 0 or not t.endswith(")"):
        return None
    depth = 0
    for i in range(open_at, len(t)):
        if t[i] == "(":
            depth += 1
        elif t[i] == ")":
            depth -= 1
            if depth == 0 and i != len(t) - 1:
                return None
    if depth != 0:
        return None
    return (t[:open_at], t[open_at + 1:-1])


def _parse_nested(t, depth):
    """A colour inside color-mix(), or at the top for the functions and
    hex."""
    if depth > MAX_MIX_DEPTH:
        return None
    if t.startswith("#"):
        return _hex(t)
    fn = _function(t)
    if fn is not None:
        name, args = fn
        if name == "color-mix":
            return _mix(args, depth)
        return _read(name, args)
    if t == "transparent":
        return _Color("srgb", [0.0, 0.0, 0.0], 0.0)
    entry = NAMED_RGB.get(t)
    if entry is None:
        return None
    return _Color("srgb", [float(v) for v in entry])


def parse(value: str, names: dict):
    """What Adi.CSS_Color.Parse makes of value; names maps a CSS name
    to its Named_Color."""
    t = value.strip(_SPACE_CHARS)
    if len(t) > MAX_COLOR_LENGTH:
        return None
    # ASCII alone, as the Ada body folds case: U+212A KELVIN SIGN is
    # not a k.
    t = t.translate(_ASCII_LOWER)
    if t in names:
        return ("named", names[t])
    col = _parse_nested(t, 0)
    return None if col is None else _to_value(col)


# A named colour's channels, for color-mix(): Named_Color_RGB in
# src/adi-css_styles.adb.
NAMED_RGB = {
    "black": (0, 0, 0),
    "silver": (192, 192, 192),
    "gray": (128, 128, 128),
    "white": (255, 255, 255),
    "maroon": (128, 0, 0),
    "red": (255, 0, 0),
    "purple": (128, 0, 128),
    "fuchsia": (255, 0, 255),
    "green": (0, 128, 0),
    "lime": (0, 255, 0),
    "olive": (128, 128, 0),
    "yellow": (255, 255, 0),
    "navy": (0, 0, 128),
    "blue": (0, 0, 255),
    "teal": (0, 128, 128),
    "aqua": (0, 255, 255),
    "aliceblue": (240, 248, 255),
    "antiquewhite": (250, 235, 215),
    "aquamarine": (127, 255, 212),
    "azure": (240, 255, 255),
    "beige": (245, 245, 220),
    "bisque": (255, 228, 196),
    "blanchedalmond": (255, 235, 205),
    "blueviolet": (138, 43, 226),
    "brown": (165, 42, 42),
    "burlywood": (222, 184, 135),
    "cadetblue": (95, 158, 160),
    "chartreuse": (127, 255, 0),
    "chocolate": (210, 105, 30),
    "coral": (255, 127, 80),
    "cornflowerblue": (100, 149, 237),
    "cornsilk": (255, 248, 220),
    "crimson": (220, 20, 60),
    "cyan": (0, 255, 255),
    "darkblue": (0, 0, 139),
    "darkcyan": (0, 139, 139),
    "darkgoldenrod": (184, 134, 11),
    "darkgray": (169, 169, 169),
    "darkgreen": (0, 100, 0),
    "darkgrey": (169, 169, 169),
    "darkkhaki": (189, 183, 107),
    "darkmagenta": (139, 0, 139),
    "darkolivegreen": (85, 107, 47),
    "darkorange": (255, 140, 0),
    "darkorchid": (153, 50, 204),
    "darkred": (139, 0, 0),
    "darksalmon": (233, 150, 122),
    "darkseagreen": (143, 188, 143),
    "darkslateblue": (72, 61, 139),
    "darkslategray": (47, 79, 79),
    "darkslategrey": (47, 79, 79),
    "darkturquoise": (0, 206, 209),
    "darkviolet": (148, 0, 211),
    "deeppink": (255, 20, 147),
    "deepskyblue": (0, 191, 255),
    "dimgray": (105, 105, 105),
    "dimgrey": (105, 105, 105),
    "dodgerblue": (30, 144, 255),
    "firebrick": (178, 34, 34),
    "floralwhite": (255, 250, 240),
    "forestgreen": (34, 139, 34),
    "gainsboro": (220, 220, 220),
    "ghostwhite": (248, 248, 255),
    "gold": (255, 215, 0),
    "goldenrod": (218, 165, 32),
    "greenyellow": (173, 255, 47),
    "grey": (128, 128, 128),
    "honeydew": (240, 255, 240),
    "hotpink": (255, 105, 180),
    "indianred": (205, 92, 92),
    "indigo": (75, 0, 130),
    "ivory": (255, 255, 240),
    "khaki": (240, 230, 140),
    "lavender": (230, 230, 250),
    "lavenderblush": (255, 240, 245),
    "lawngreen": (124, 252, 0),
    "lemonchiffon": (255, 250, 205),
    "lightblue": (173, 216, 230),
    "lightcoral": (240, 128, 128),
    "lightcyan": (224, 255, 255),
    "lightgoldenrodyellow": (250, 250, 210),
    "lightgray": (211, 211, 211),
    "lightgreen": (144, 238, 144),
    "lightgrey": (211, 211, 211),
    "lightpink": (255, 182, 193),
    "lightsalmon": (255, 160, 122),
    "lightseagreen": (32, 178, 170),
    "lightskyblue": (135, 206, 250),
    "lightslategray": (119, 136, 153),
    "lightslategrey": (119, 136, 153),
    "lightsteelblue": (176, 196, 222),
    "lightyellow": (255, 255, 224),
    "limegreen": (50, 205, 50),
    "linen": (250, 240, 230),
    "magenta": (255, 0, 255),
    "mediumaquamarine": (102, 205, 170),
    "mediumblue": (0, 0, 205),
    "mediumorchid": (186, 85, 211),
    "mediumpurple": (147, 112, 219),
    "mediumseagreen": (60, 179, 113),
    "mediumslateblue": (123, 104, 238),
    "mediumspringgreen": (0, 250, 154),
    "mediumturquoise": (72, 209, 204),
    "mediumvioletred": (199, 21, 133),
    "midnightblue": (25, 25, 112),
    "mintcream": (245, 255, 250),
    "mistyrose": (255, 228, 225),
    "moccasin": (255, 228, 181),
    "navajowhite": (255, 222, 173),
    "oldlace": (253, 245, 230),
    "olivedrab": (107, 142, 35),
    "orange": (255, 165, 0),
    "orangered": (255, 69, 0),
    "orchid": (218, 112, 214),
    "palegoldenrod": (238, 232, 170),
    "palegreen": (152, 251, 152),
    "paleturquoise": (175, 238, 238),
    "palevioletred": (219, 112, 147),
    "papayawhip": (255, 239, 213),
    "peachpuff": (255, 218, 185),
    "peru": (205, 133, 63),
    "pink": (255, 192, 203),
    "plum": (221, 160, 221),
    "powderblue": (176, 224, 230),
    "rosybrown": (188, 143, 143),
    "royalblue": (65, 105, 225),
    "saddlebrown": (139, 69, 19),
    "salmon": (250, 128, 114),
    "sandybrown": (244, 164, 96),
    "seagreen": (46, 139, 87),
    "seashell": (255, 245, 238),
    "sienna": (160, 82, 45),
    "skyblue": (135, 206, 235),
    "slateblue": (106, 90, 205),
    "slategray": (112, 128, 144),
    "slategrey": (112, 128, 144),
    "snow": (255, 250, 250),
    "springgreen": (0, 255, 127),
    "steelblue": (70, 130, 180),
    "tan": (210, 180, 140),
    "thistle": (216, 191, 216),
    "tomato": (255, 99, 71),
    "turquoise": (64, 224, 208),
    "violet": (238, 130, 238),
    "wheat": (245, 222, 179),
    "whitesmoke": (245, 245, 245),
    "yellowgreen": (154, 205, 50),
    "rebeccapurple": (102, 51, 153),
}
