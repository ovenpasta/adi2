Vendored upstream sources

Two Noto faces with Hebrew and Arabic coverage, unmodified, so tests
that shape right-to-left text find the same glyphs on every machine.
Only tests load them; the library does not embed them.

- `NotoSansHebrew-Regular.ttf`: Noto Sans Hebrew, Version 3.001
  - https://github.com/notofonts/notofonts.github.io/raw/main/fonts/NotoSansHebrew/hinted/ttf/NotoSansHebrew-Regular.ttf
  - notofonts.github.io commit 40ae54ff25c9e0ad997f62fde48297dd9dfe51c8
  - SHA-256: cdefaf8efd47045f6820928eba84db5bed7557539328952b5f828315485e02ee
  - Licence text: `OFL-Hebrew.txt` (https://github.com/notofonts/hebrew/blob/main/OFL.txt)
- `NotoSansArabic-Regular.ttf`: Noto Sans Arabic, Version 2.013
  - https://github.com/notofonts/notofonts.github.io/raw/main/fonts/NotoSansArabic/hinted/ttf/NotoSansArabic-Regular.ttf
  - notofonts.github.io commit 4dba672c5e3c703bc97966db0f39995bc5d43b5f
  - SHA-256: bdff3e5659d67e67def05b33f749683b9376ae819d65d3dd62ac4640b3aaef48
  - Licence text: `OFL-Arabic.txt` (https://github.com/notofonts/arabic/blob/main/OFL.txt)

License: OFL-1.1; the text is also `LICENSES/OFL-1.1.txt`.
