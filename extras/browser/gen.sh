#!/usr/bin/env bash
#  Regenerate the browser's Ada from its XML and CSS. Run from the crate
#  root, which is what the <link href> in the XML is relative to.
set -euo pipefail

ADI=${ADI_ROOT:-../..}
OUT=generated

mkdir -p "$OUT"

python3 "$ADI/tools/css_to_ada.py" \
    css/browser.css "$OUT/browser_styles.ads" \
    --package-name=Browser_Styles

python3 "$ADI/tools/xml_to_ada.py" \
    xml/browser.xml \
    --output-dir "$OUT" \
    --package-name Browser_UI

echo "browser: codegen up to date"
