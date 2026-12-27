Vendored upstream sources

From https://github.com/ovenpasta/wuffada at
`f6e66220`: of `ada/`, the hand-written and proved libraries
(`src/root`, `base`, `pixel`, `ycck`, `token`, `runtime`, `simd`), the
generated decoders Adi uses (`gen`: BMP, GIF, JPEG, PNG, VP8, WebP,
Zlib, Deflate, Adler-32, CRC-32, scalar and SIMD), `gnat.adc`, and
`LICENSES/`. `tools/vendor_wuffada.sh` copies them.

- `wuffada.gpr` is Adi's: wuffada's two profiles under Adi's three, the
  SIMD units behind `ADI_WUFFS_SIMD`.
- `target/wuffs-runtime-target.ads` is Adi's, in place of wuffada's one
  for each word size: it asks the compiler.
- Not vendored: the other decoders, `src/strconv`, the tests, the
  generator.

No local patches. The generated files say DO NOT EDIT: change the
generator upstream.
