#!/usr/bin/env bash
# SDL3 and SDL3_ttf for Android, as shared libraries aligned for 16 KB
# pages, installed in DIR: the Makefile's SDL3_ROOT.
#   DIR/<ABI>/lib, DIR/<ABI>/include   the libraries, for each ABI
#   DIR/java                           SDL's Java part, SDLActivity
# Usage: android/build_sdl3.sh DIR [WORK]
# WORK holds the sources and build trees; by default a temporary
# directory, removed afterwards.
# Environment:
#   ANDROID_NDK   the NDK, r28 or later (required)
#   ANDROID_ABIS  default: "arm64-v8a"; also armeabi-v7a and x86_64
#   ANDROID_API   default: 29, the least that GNAT-LLVM's runtime takes
#   SDL_STATIC    ON: static libraries as well, which "make check" links
# Also needed: cmake, ninja, curl and git.
set -euo pipefail

SDL_VERSION=3.4.2
SDL_SHA256=ef39a2e3f9a8a78296c40da701967dd1b0d0d6e267e483863ce70f8a03b4050c
SDL_TTF_VERSION=3.2.2
SDL_TTF_SHA256=63547d58d0185c833213885b635a2c0548201cc8f301e6587c0be1a67e1e045d

: "${ANDROID_NDK:?set it to the root of the Android NDK}"
read -r -a ABIS <<< "${ANDROID_ABIS:-arm64-v8a}"
API=${ANDROID_API:-29}
STATIC=${SDL_STATIC:-OFF}

DIR=$(mkdir -p "${1:?usage: $0 DIR [WORK]}" && cd "$1" && pwd)
if [ -n "${2:-}" ]; then
    WORK=$(mkdir -p "$2" && cd "$2" && pwd)
else
    WORK=$(mktemp -d)
    trap 'rm -rf "$WORK"' EXIT
fi
cd "$WORK"

# fetch NAME URL SHA256: the release tarball, checked, unpacked once
fetch() {
    [ -f "$1.tar.gz" ] || curl -fsSL -o "$1.tar.gz" "$2"
    echo "$3  $1.tar.gz" | sha256sum -c --quiet
    [ -d "$1" ] || tar -xf "$1.tar.gz"
}

fetch "SDL3-$SDL_VERSION" \
    "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL3-$SDL_VERSION.tar.gz" \
    "$SDL_SHA256"
fetch "SDL3_ttf-$SDL_TTF_VERSION" \
    "https://github.com/libsdl-org/SDL_ttf/releases/download/release-$SDL_TTF_VERSION/SDL3_ttf-$SDL_TTF_VERSION.tar.gz" \
    "$SDL_TTF_SHA256"
# FreeType and HarfBuzz, vendored
[ -d "SDL3_ttf-$SDL_TTF_VERSION/external/freetype/src" ] ||
    (cd "SDL3_ttf-$SDL_TTF_VERSION/external" && sh download.sh --depth 1)

# Text decorations in the text's colour: the change of
# deps/issues/sdl_ttf_text_decoration_color.patch
ENGINE=SDL3_ttf-$SDL_TTF_VERSION/src/SDL_renderer_textengine.c
OLD='if (sequence->image_type == TTF_IMAGE_ALPHA) {'
NEW='if (sequence->image_type == TTF_IMAGE_ALPHA || sequence->texture == NULL) {'
if ! grep -qF "$NEW" "$ENGINE"; then
    [ "$(grep -cF "$OLD" "$ENGINE")" = 1 ] ||
        { echo "$ENGINE is not as the patch expects" >&2; exit 1; }
    sed -i "s/$OLD/${NEW//|/\\|}/" "$ENGINE"
    grep -qF "$NEW" "$ENGINE"
fi

for ABI in "${ABIS[@]}"; do
    FLAGS=(-G Ninja -DCMAKE_BUILD_TYPE=Release
           -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK/build/cmake/android.toolchain.cmake"
           -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API"
           -DANDROID_STL=c++_static
           -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON
           -DCMAKE_INSTALL_PREFIX="$DIR/$ABI" -DCMAKE_INSTALL_LIBDIR=lib)

    echo "== SDL3 $SDL_VERSION, $ABI"
    cmake -S "SDL3-$SDL_VERSION" -B "sdl3-$ABI" "${FLAGS[@]}" \
        -DSDL_SHARED=ON -DSDL_STATIC="$STATIC" -DSDL_TEST_LIBRARY=OFF \
        -DSDL_ANDROID_JAR=OFF
    cmake --build "sdl3-$ABI" ${JOBS:+-j "$JOBS"}
    cmake --install "sdl3-$ABI"

    SHARED=(ON)
    [ "$STATIC" = OFF ] || SHARED=(ON OFF)
    for LIBS in "${SHARED[@]}"; do
        echo "== SDL3_ttf $SDL_TTF_VERSION, $ABI (shared: $LIBS)"
        cmake -S "SDL3_ttf-$SDL_TTF_VERSION" -B "sdl3-ttf-$ABI-$LIBS" \
            "${FLAGS[@]}" -DBUILD_SHARED_LIBS="$LIBS" \
            -DSDLTTF_VENDORED=ON -DSDLTTF_HARFBUZZ=ON -DSDLTTF_PLUTOSVG=OFF \
            -DSDLTTF_SAMPLES=OFF -DSDLTTF_INSTALL=ON \
            -DSDL3_DIR="$WORK/sdl3-$ABI"
        cmake --build "sdl3-ttf-$ABI-$LIBS" ${JOBS:+-j "$JOBS"}
        cmake --install "sdl3-ttf-$ABI-$LIBS"
    done
done

mkdir -p "$DIR/java"
cp -r "SDL3-$SDL_VERSION/android-project/app/src/main/java/." "$DIR/java/"
cp "SDL3-$SDL_VERSION/LICENSE.txt" "$DIR/LICENSE-SDL3.txt"
cp "SDL3_ttf-$SDL_TTF_VERSION/LICENSE.txt" "$DIR/LICENSE-SDL3_ttf.txt"
cp "SDL3_ttf-$SDL_TTF_VERSION/external/freetype/docs/FTL.TXT" "$DIR/LICENSE-FreeType.txt"
cp "SDL3_ttf-$SDL_TTF_VERSION/external/harfbuzz/COPYING" "$DIR/LICENSE-HarfBuzz.txt"

ls -l "$DIR"/*/lib/libSDL3*
