Vendored upstream sources

- `cacert.pem`: curl's extract of the CA certificates in Mozilla's
  root store (NSS `certdata.txt`), unmodified:
  - https://curl.se/ca/cacert.pem (see https://curl.se/docs/caextract.html)
  - Mozilla's data as of: Thu Nov  5 04:12:01 2026 GMT
  - SHA-256: 427c064216761a1e72a8b30f0d954d08cb6e4435a82091fb865afd20c8497285
  - Certificates: 118

The browser (`extras/browser`) embeds it, byte for byte, as its trust
anchors of last resort: `extras/browser/gen.sh` turns it into Ada with
`tools/binary_to_ada.py`. `tools/refresh_ca_bundle.sh` replaces it with
the current extract and updates the lines above. The SHA-256 it checks
the download against comes from the same origin
(https://curl.se/ca/cacert.pem.sha256): it catches corruption, not a
compromise of curl.se.

License: MPL-2.0, as Mozilla's `certdata.txt`; the text is
`LICENSES/MPL-2.0.txt`. A build of the browser carries this file
unmodified; its source form is this file and the URL above.
