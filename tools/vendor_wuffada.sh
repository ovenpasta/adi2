#!/bin/sh
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
#
#  Copies into vendor/wuffada what Adi uses of a wuffada checkout or
#  release: tools/vendor_wuffada.sh /path/to/wuffada
#  Then name the commit or release in vendor/wuffada/VENDORED_SOURCES.md.
set -eu

src="${1:?usage: vendor_wuffada.sh /path/to/wuffada}/ada"
dst="$(cd "$(dirname "$0")/.." && pwd)/vendor/wuffada"

#  The decoders Adi.Image_Decoder uses, and what they are built on.
common="bmp gif vp8 webp zlib"
by_cpu="adler32 crc32 deflate jpeg png"

dirs="src/root src/base src/pixel src/ycck src/token src/runtime src/simd src/simd/cpu"

for d in $dirs gen; do
   rm -rf "${dst:?}/$d"
done
for d in $dirs; do
   mkdir -p "$dst/$d"
   cp "$src/$d"/*.ad[sb] "$dst/$d/"
done
mkdir -p "$dst/gen/scalar" "$dst/gen/simd"
cp "$src/gen/wuffs-std.ads" "$dst/gen/"
for u in $common; do
   cp "$src/gen/wuffs-std-$u".ad[sb] "$dst/gen/"
done
for u in $by_cpu; do
   cp "$src/gen/scalar/wuffs-std-$u".ad[sb] "$dst/gen/scalar/"
   cp "$src/gen/simd/wuffs-std-$u".ad[sb] "$src/gen/simd/wuffs-std-$u"-*.ad[sb] \
      "$dst/gen/simd/"
done
cp "$src/gnat.adc" "$dst/"
