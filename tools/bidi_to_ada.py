#!/usr/bin/env python3
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
"""The Unicode bidi classes and paired brackets as an Ada table.

    python3 tools/bidi_to_ada.py --version 18.0.0 \\
        DerivedBidiClass.txt BidiBrackets.txt UnicodeData.txt \\
        src/adi-bidi_data.ads

The files are from https://www.unicode.org/Public/<version>/ucd/
(DerivedBidiClass.txt under extracted/). Every code point is L unless
an @missing line or a data line of DerivedBidiClass.txt says otherwise;
the table holds the ranges that are not L, adjacent ones of one class
merged, sorted for a binary search. The brackets of BidiBrackets.txt
are sorted by code point, each with the key a pair matches on: the
closing bracket's, after the canonical singleton decomposition
UnicodeData.txt gives it (U+2329 and U+232A match as U+3008 and
U+3009, rule BD16). The header records the sources, the Unicode
version and each file's first line and date.

DerivedBidiClass.txt and BidiBrackets.txt are checked against --version
by their first line; UnicodeData.txt has no header to check, so it must
be fetched from the same version's directory by hand.
"""

import argparse
import re
import sys

BASE_URL = "https://www.unicode.org/Public/{version}/ucd/"
PACKAGE = "Adi.Bidi_Data"
MAX_CODE = 0x10FFFF

#  UAX #9 Table 4 order: strong, weak, neutral, explicit.
CLASSES = ["L", "R", "AL", "EN", "ES", "ET", "AN", "CS", "NSM", "BN",
           "B", "S", "WS", "ON", "LRE", "LRO", "RLE", "RLO", "PDF",
           "LRI", "RLI", "FSI", "PDI"]

LONG_NAMES = {
    "Left_To_Right": "L", "Right_To_Left": "R", "Arabic_Letter": "AL",
    "European_Number": "EN", "European_Separator": "ES",
    "European_Terminator": "ET", "Arabic_Number": "AN",
    "Common_Separator": "CS", "Nonspacing_Mark": "NSM",
    "Boundary_Neutral": "BN", "Paragraph_Separator": "B",
    "Segment_Separator": "S", "White_Space": "WS", "Other_Neutral": "ON",
    "Left_To_Right_Embedding": "LRE", "Left_To_Right_Override": "LRO",
    "Right_To_Left_Embedding": "RLE", "Right_To_Left_Override": "RLO",
    "Pop_Directional_Format": "PDF", "Left_To_Right_Isolate": "LRI",
    "Right_To_Left_Isolate": "RLI", "First_Strong_Isolate": "FSI",
    "Pop_Directional_Isolate": "PDI",
}

RANGE_RE = re.compile(r"^([0-9A-F]{4,6})(?:\.\.([0-9A-F]{4,6}))?$")


def class_of(name):
    name = name.strip()
    if name in CLASSES:
        return name
    if name in LONG_NAMES:
        return LONG_NAMES[name]
    raise ValueError(f"not a bidi class: {name!r}")


def parse_range(text):
    m = RANGE_RE.match(text.strip())
    if not m:
        raise ValueError(f"not a code point range: {text!r}")
    first = int(m.group(1), 16)
    last = int(m.group(2), 16) if m.group(2) else first
    if first > last or last > MAX_CODE:
        raise ValueError(f"bad range: {text!r}")
    return first, last


def file_header(text):
    """The first line and the date line of a UCD file, without '# '."""
    lines = [ln[1:].strip() for ln in text.splitlines()[:3] if ln.startswith("#")]
    name = lines[0] if lines else ""
    date = next((ln for ln in lines if ln.startswith("Date:")), "")
    if not name or not date:
        raise ValueError("no file name and date header")
    return name, date


def read_classes(text):
    """The class of every code point, as a list of MAX_CODE + 1."""
    classes = ["L"] * (MAX_CODE + 1)
    explicit = []
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("# @missing:"):
            rng, name = line[len("# @missing:"):].split(";")
            first, last = parse_range(rng)
            c = class_of(name)
            classes[first:last + 1] = [c] * (last - first + 1)
            continue
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        fields = line.split(";")
        if len(fields) != 2:
            raise ValueError(f"not a data line: {raw!r}")
        explicit.append((parse_range(fields[0]), class_of(fields[1])))
    if not explicit:
        raise ValueError("no data lines")
    for (first, last), c in explicit:
        classes[first:last + 1] = [c] * (last - first + 1)
    return classes


def non_l_ranges(classes):
    """(first, last, class) for every maximal run that is not L."""
    out = []
    start = 0
    for cp in range(1, MAX_CODE + 2):
        if cp > MAX_CODE or classes[cp] != classes[start]:
            if classes[start] != "L":
                out.append((start, cp - 1, classes[start]))
            start = cp
    return out


def read_singletons(text):
    """Code point -> its canonical singleton decomposition."""
    out = {}
    for raw in text.splitlines():
        fields = raw.split(";")
        if len(fields) < 6 or not fields[5] or fields[5].startswith("<"):
            continue
        parts = fields[5].split()
        if len(parts) == 1:
            out[int(fields[0], 16)] = int(parts[0], 16)
    return out


def read_brackets(text, singletons):
    """(code, key, is_open) sorted by code: key is the closing bracket
    of the pair, canonically decomposed."""
    out = {}
    for raw in text.splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        fields = [f.strip() for f in line.split(";")]
        if len(fields) != 3 or fields[2] not in ("o", "c"):
            raise ValueError(f"not a bracket line: {raw!r}")
        code = int(fields[0], 16)
        pair = int(fields[1], 16)
        is_open = fields[2] == "o"
        closing = pair if is_open else code
        out[code] = (code, singletons.get(closing, closing), is_open)
    if not out:
        raise ValueError("no brackets")
    return [out[k] for k in sorted(out)]


def to_ada(version, sources, ranges, brackets, package=PACKAGE):
    out = ["--  Generated by tools/bidi_to_ada.py: do not edit.",
           f"--  Unicode {version} Character Database, Unicode-3.0 licensed",
           "--  (LICENSES/Unicode-3.0.txt):"]
    for url, name, date in sources:
        out.append(f"--    {url}")
        out.append(f"--      {name}, {date}")
    out += [
        "",
        "pragma Ada_2022;",
        "",
        "--  Bidi_Class of every code point (UAX #9 Table 4): the ranges",
        "--  that are not L, sorted, a code point in none being L. And the",
        "--  paired brackets (rule BD16), sorted by code point, each with the",
        "--  closing bracket of its pair after canonical decomposition, which",
        "--  is what an opening and a closing bracket match on.",
        f"package {package} is",
        "",
        f'   Unicode_Version : constant String := "{version}";',
        "",
        "   type Bidi_Class is",
    ]
    names = ", ".join(CLASSES)
    out.append(f"     ({names});")
    out += [
        "",
        "   type Code_Point is range 0 .. 16#10FFFF#;",
        "",
        "   type Class_Range is record",
        "      First, Last : Code_Point;",
        "      Class       : Bidi_Class;",
        "   end record;",
        "",
        f"   Range_Count : constant := {len(ranges)};",
        "",
        "   Ranges : constant array (1 .. Range_Count) of Class_Range :=",
    ]
    for i, (first, last, c) in enumerate(ranges):
        lead = "     [" if i == 0 else "      "
        tail = "];" if i == len(ranges) - 1 else ","
        out.append(f"{lead}(16#{first:04X}#, 16#{last:04X}#, {c}){tail}")
    out += [
        "",
        "   type Bracket is record",
        "      Code    : Code_Point;",
        "      Key     : Code_Point;",
        "      Opening : Boolean;",
        "   end record;",
        "",
        f"   Bracket_Count : constant := {len(brackets)};",
        "",
        "   Brackets : constant array (1 .. Bracket_Count) of Bracket :=",
    ]
    for i, (code, key, is_open) in enumerate(brackets):
        lead = "     [" if i == 0 else "      "
        tail = "];" if i == len(brackets) - 1 else ","
        out.append(f"{lead}(16#{code:04X}#, 16#{key:04X}#, {is_open}){tail}")
    out += ["", f"end {package};", ""]
    return "\n".join(out)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--version", required=True, help="the Unicode version, e.g. 18.0.0")
    parser.add_argument("classes", help="DerivedBidiClass.txt")
    parser.add_argument("brackets", help="BidiBrackets.txt")
    parser.add_argument("unicode_data", help="UnicodeData.txt")
    parser.add_argument("output", help="the .ads to write")
    parser.add_argument("--package-name", default=PACKAGE)
    args = parser.parse_args(argv)
    if not re.match(r"^\d+\.\d+\.\d+$", args.version):
        parser.error("--version is like 18.0.0")

    def read(path):
        with open(path, encoding="utf-8") as f:
            return f.read()

    class_text = read(args.classes)
    bracket_text = read(args.brackets)
    data_text = read(args.unicode_data)
    for name, text in (("DerivedBidiClass", class_text), ("BidiBrackets", bracket_text)):
        first = file_header(text)[0]
        if f"{name}-{args.version}" not in first:
            parser.error(f"{name} file is {first!r}, not version {args.version}")

    base = BASE_URL.format(version=args.version)
    sources = [
        (base + "extracted/DerivedBidiClass.txt", *file_header(class_text)),
        (base + "BidiBrackets.txt", *file_header(bracket_text)),
        (base + "UnicodeData.txt", "UnicodeData.txt",
         "canonical singletons of the brackets; no header, version not checked"),
    ]
    ranges = non_l_ranges(read_classes(class_text))
    brackets = read_brackets(bracket_text, read_singletons(data_text))
    with open(args.output, "w", encoding="ascii", newline="\n") as f:
        f.write(to_ada(args.version, sources, ranges, brackets, args.package_name))
    print(f"{args.output}: {len(ranges)} ranges, {len(brackets)} brackets, Unicode {args.version}")


if __name__ == "__main__":
    sys.exit(main())
