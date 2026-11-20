#!/usr/bin/env bash
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
#
#  tools/refresh_ca_bundle.sh [--allow-older]
#
#  Replaces vendor/mozilla-ca/cacert.pem with curl's current extract of
#  Mozilla's CA set and records its date, SHA-256 and certificate count
#  in vendor/mozilla-ca/VENDORED_SOURCES.md. extras/browser/gen.sh
#  embeds it on the browser's next build.
#
#  The SHA-256 it is checked against comes from the same origin
#  (curl.se, over https): it catches a corrupt or cut-short download,
#  not a compromise of curl.se. A bundle dated before the vendored one
#  is refused unless --allow-older is given.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${ROOT}/vendor/mozilla-ca"
NOTES="${DEST}/VENDORED_SOURCES.md"
URL="https://curl.se/ca/cacert.pem"
#  The browser's tests want more than this many.
MIN_CERTIFICATES=100
#  Bytes either download may bring; the bundle is about 200 KiB.
MAX_BYTES=$((4 * 1024 * 1024))

ALLOW_OLDER=0
case "${1:-}" in
  "") ;;
  --allow-older) ALLOW_OLDER=1 ;;
  *) echo "usage: $0 [--allow-older]" >&2; exit 2 ;;
esac

fail() { echo "refresh_ca_bundle: $*" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

for F in cacert.pem cacert.pem.sha256; do
  curl -fsSL --proto '=https' --max-filesize "${MAX_BYTES}" -o "${TMP}/${F}" "${URL%cacert.pem}${F}"
done

sha256() {
  if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi \
    | cut -d' ' -f1
}
WANT="$(cut -d' ' -f1 "${TMP}/cacert.pem.sha256" | tr -d '\r\n')"
GOT="$(sha256 "${TMP}/cacert.pem")"
[[ "${WANT}" =~ ^[0-9a-f]{64}$ ]] || fail "no SHA-256 in ${URL}.sha256"
[[ "${GOT}" == "${WANT}" ]] || fail "SHA-256 ${GOT} is not the published ${WANT}"

BLOCKS="$(grep -c '^-----BEGIN ' "${TMP}/cacert.pem" || true)"
CERTS="$(grep -c '^-----BEGIN CERTIFICATE-----$' "${TMP}/cacert.pem" || true)"
if [[ "${BLOCKS}" != "${CERTS}" || "${CERTS}" -le "${MIN_CERTIFICATES}" ]]; then
  fail "${CERTS} certificates in ${BLOCKS} blocks"
fi

date_of() {
  sed -n 's/^## Certificate data from Mozilla as of: //p' "$1" | tr -d '\r' | head -n 1
}
#  Seconds since the epoch of a date as curl writes it.
seconds_of() {
  LC_ALL=C python3 -I -c 'import calendar, sys, time
print(calendar.timegm(time.strptime(" ".join(sys.argv[1].split()), "%a %b %d %H:%M:%S %Y GMT")))' "$1"
}
DATE="$(date_of "${TMP}/cacert.pem")"
[[ -n "${DATE}" ]] || fail "no date line"
NEW="$(seconds_of "${DATE}")" || fail "unreadable date: ${DATE}"
OLD_DATE="$(date_of "${DEST}/cacert.pem")"
OLD="$(seconds_of "${OLD_DATE}")" || fail "unreadable date in the vendored bundle: ${OLD_DATE}"
if [[ "${NEW}" -lt "${OLD}" && "${ALLOW_OLDER}" -ne 1 ]]; then
  fail "${DATE} is older than the vendored ${OLD_DATE} (--allow-older to take it)"
fi

cp "${NOTES}" "${TMP}/notes.md"
sed -i.bak \
  -e "s|^\( *\)- Mozilla's data as of: .*|\1- Mozilla's data as of: ${DATE}|" \
  -e "s|^\( *\)- SHA-256: .*|\1- SHA-256: ${GOT}|" \
  -e "s|^\( *\)- Certificates: .*|\1- Certificates: ${CERTS}|" \
  "${TMP}/notes.md"
grep -qxF -- "  - Mozilla's data as of: ${DATE}" "${TMP}/notes.md" \
  && grep -qxF -- "  - SHA-256: ${GOT}" "${TMP}/notes.md" \
  && grep -qxF -- "  - Certificates: ${CERTS}" "${TMP}/notes.md" \
  || fail "${NOTES} lacks the date, SHA-256 or count line to update"

cp "${TMP}/cacert.pem" "${DEST}/cacert.pem"
cp "${TMP}/notes.md" "${NOTES}"
echo "refresh_ca_bundle: ${CERTS} certificates as of ${DATE}, SHA-256 ${GOT}"
