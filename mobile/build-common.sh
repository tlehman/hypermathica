# Sourced by build-lean-ios.sh and build-lean-android.sh: sources, patches, C generation, and one
# generic "cross-compile everything for target T" function. Never deletes anything: outputs are
# written under a temporary name and renamed.
#
# Env: JOBS (5), HM_MOBILE_WORK (mobile/.work), LEAN_TOOLCHAIN_DIR (elan's v4.37.0)
set -euo pipefail
MOBILE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
WORK=${HM_MOBILE_WORK:-$MOBILE/.work}
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)
export JOBS=${JOBS:-5}
export LEAN_TOOLCHAIN_DIR=${LEAN_TOOLCHAIN_DIR:-$HOME/.elan/toolchains/leanprover--lean4---v4.37.0}
CMAKE=${CMAKE:-$(command -v cmake || echo "$HOME/.local/bin/cmake")}

LEAN_TAG=v4.37.0
LEAN_COMMIT=8ace68f13a4e75a6379035dc8cb6366221ca8c1d
# versions Lean 4.37.0 itself pins (src/CMakeLists.txt, CMakeLists.txt)
UV_TAG=v1.53.0
UV_COMMIT=840404ce8ba7cc0204be52389a6cfff9f2c90fb6
MI_TAG=v3.4.5
MI_COMMIT=acf2fdd329f9dc2a7ffe3f12a133fe7175e39378
CADICAL_TAG=rel-3.0.1
CADICAL_COMMIT=c60730422e758ef1cebe7aeddf2dda31c996bf04
GMP_VERSION=6.3.0
GMP_SHA256=a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898

clone() { # url tag commit dir
  [ -d "$4/.git" ] || git -c advice.detachedHead=false clone -q --depth 1 -b "$2" "$1" "$4"
  [ "$(git -C "$4" rev-parse HEAD)" = "$3" ] || { echo "error: $4 is not at $3" >&2; exit 1; }
}

fetch_sources() {
  "$LEAN_TOOLCHAIN_DIR/bin/lean" --version | grep -q "$LEAN_COMMIT" \
    || { echo "error: host toolchain is not the $LEAN_TAG release" >&2; exit 1; }
  clone https://github.com/leanprover/lean4.git "$LEAN_TAG" "$LEAN_COMMIT" "$WORK/lean4"
  clone https://github.com/libuv/libuv.git "$UV_TAG" "$UV_COMMIT" "$WORK/libuv"
  clone https://github.com/microsoft/mimalloc.git "$MI_TAG" "$MI_COMMIT" "$WORK/mimalloc"
  clone https://github.com/arminbiere/cadical.git "$CADICAL_TAG" "$CADICAL_COMMIT" "$WORK/cadical"
  mkdir -p "$WORK/dl"
  local tar=$WORK/dl/gmp-$GMP_VERSION.tar.xz p
  [ -f "$tar" ] || curl -fsSL -o "$tar" "https://ftp.gnu.org/gnu/gmp/gmp-$GMP_VERSION.tar.xz"
  echo "$GMP_SHA256  $tar" | shasum -a 256 -c - >/dev/null
  [ -d "$WORK/gmp-$GMP_VERSION" ] || tar -C "$WORK" -xf "$tar"
  for p in "$MOBILE"/patches/*.patch; do # <repo>-<what>.patch
    p_repo=$(basename "$p"); p_repo=$WORK/${p_repo%%-*}
    git -C "$p_repo" apply --check -R "$p" 2>/dev/null && continue # already applied
    git -C "$p_repo" apply "$p"
  done
}

# write stdin to $1, leaving the file (and its timestamp) alone if nothing changed
put() {
  cat > "$1.new"
  cmp -s "$1.new" "$1" || cp "$1.new" "$1"
}

# build_target NAME: expects CC CXX AR RANLIB TFLAGS(target+sysroot) DEFS GMP_HOST CMAKE_TARGET_ARGS
#   PLATFORM_TARGET SHARED(output file name) SHARED_LDFLAGS LIBS
build_target() {
  local T=$1 B=$WORK/build/$1 OUT=$MOBILE/out/$1 L=$WORK/lean4/src h
  mkdir -p "$B/inc/lean" "$B/util" "$B/gmp" "$OUT/lib" "$OUT/include/lean"

  # Generated headers. The githash must be the release's: it is stored in every .olean header.
  sed -e "s/^#define LEAN_PLATFORM_TARGET .*/#define LEAN_PLATFORM_TARGET \"$PLATFORM_TARGET\"/" \
    "$LEAN_TOOLCHAIN_DIR/include/lean/version.h" | put "$B/inc/lean/version.h"
  put "$B/inc/lean/config.h" < "$LEAN_TOOLCHAIN_DIR/include/lean/config.h"
  put "$B/inc/lean/mimalloc.h" < "$WORK/mimalloc/include/mimalloc.h"
  for h in lean.h lean_gmp.h lean_libuv.h; do put "$B/inc/lean/$h" < "$L/include/lean/$h"; done
  sed "s/@GIT_SHA1@/$LEAN_COMMIT/" "$L/githash.h.in" | put "$B/githash.h"
  sed 's/@[A-Z_]*@//g' "$L/util/ffi.cpp" | put "$B/util/ffi.cpp"
  cp "$B/inc/lean/"*.h "$OUT/include/lean/"

  if [ ! -f "$OUT/lib/libgmp.a" ]; then
    echo "== $T: gmp"
    (cd "$B/gmp" && "$WORK/gmp-$GMP_VERSION/configure" --host="$GMP_HOST" --build="aarch64-apple-darwin$(uname -r)" \
        --disable-shared --enable-static --with-pic CC="$CC" CFLAGS="$TFLAGS -O2" AR="$AR" RANLIB="$RANLIB" \
        CC_FOR_BUILD="/usr/bin/cc" && make -j"$JOBS") > "$B/gmp.log" 2>&1 || { tail -30 "$B/gmp.log"; exit 1; }
    cp "$B/gmp/gmp.h" "$OUT/include/"
    cp "$B/gmp/.libs/libgmp.a" "$OUT/lib/"
  fi
  if [ ! -f "$OUT/lib/libuv.a" ]; then
    echo "== $T: libuv"
    ("$CMAKE" -S "$WORK/libuv" -B "$B/libuv" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
        -DLIBUV_BUILD_TESTS=OFF -DLIBUV_BUILD_BENCH=OFF -DLIBUV_BUILD_SHARED=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON "${CMAKE_TARGET_ARGS[@]}" \
      && "$CMAKE" --build "$B/libuv" -j "$JOBS" --target uv_a) > "$B/libuv.log" 2>&1 || { tail -30 "$B/libuv.log"; exit 1; }
    cp -R "$WORK/libuv/include/." "$OUT/include/"
    cp "$(find "$B/libuv" -name 'libuv*.a' | head -1)" "$OUT/lib/libuv.a"
  fi

  echo "== $T: Lean"
  make -f "$MOBILE/target.mk" -j"$JOBS" --no-print-directory \
    W="$WORK" B="$B" OUT="$OUT" CC="$CC" CXX="$CXX" AR="$AR" TFLAGS="$TFLAGS" DEFS="$DEFS" \
    SHARED="$SHARED" SHARED_LDFLAGS="$SHARED_LDFLAGS" LIBS="$LIBS" ${GOAL:-all}
  ls -lh "$OUT/lib"
}
