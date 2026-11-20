#!/usr/bin/env bash
#  Regenerate the browser's Ada from its XML and CSS, and the bundled
#  Mozilla roots (Browser_Trust) from vendor/mozilla-ca. Run from the
#  crate root, which is what the <link href> in the XML is relative to.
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

#  Only when the bundle or the generator changed: the body is large.
CA_PEM="$ADI/vendor/mozilla-ca/cacert.pem"
CA_ADA="$OUT/browser_ca_bundle.adb"
if [[ ! -f "$CA_ADA" || "$CA_PEM" -nt "$CA_ADA" || "$ADI/tools/binary_to_ada.py" -nt "$CA_ADA" ]]; then
    python3 "$ADI/tools/binary_to_ada.py" \
        --output-dir "$OUT" \
        --package-name Browser_CA_Bundle \
        --named mozilla-ca/cacert.pem "$CA_PEM" > /dev/null
fi

echo "browser: codegen up to date"
