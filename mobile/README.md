# Lean 4.37.0 inside a phone app

Builds the whole of Lean (runtime, kernel, elaborator, compiler, interpreter) as libraries for iOS
arm64 and Android arm64, and packs `.olean` files so that a phone can map them.

```sh
./build-lean-ios.sh       # out/iphoneos, out/iphonesimulator
./build-lean-android.sh   # out/android-arm64
./pack-oleans.sh <olean-root[:root...]> Mathlib <out-dir> [ios|android|sim]
smoke/run-ios-sim.sh <booted-udid> <packed-dir> Init,Lean [shared|static]
smoke/run-android.sh <adb-serial> <packed-dir> Init,Lean
```

Needs the elan toolchain `v4.37.0`, Xcode, an NDK, cmake. Work files go to `.work/`
(`HM_MOBILE_WORK`), parallelism is `JOBS` (5). Everything is pinned by commit or hash.

## The app on iOS

```sh
(cd ../kernel && lake exe cache get && lake build hyperkernel Mobile)
export LEAN_PATH=$(cd ../kernel && lake env printenv LEAN_PATH):$(lean --print-prefix)/lib/lean
./build-lean-ios.sh && ./build-kernel.sh iphoneos && ./build-kernel.sh iphonesimulator
xcodebuild -create-xcframework -framework out/iphoneos/hyperkernel.framework \
  -framework out/iphonesimulator/hyperkernel.framework -output out/hyperkernel.xcframework
./pack-oleans.sh "$LEAN_PATH" Mathlib,CAS,LeanTikz,Hypermathica out/iphoneos/kernel/lib ios
./pack-oleans.sh "$LEAN_PATH" Mathlib,CAS,LeanTikz,Hypermathica out/iphonesimulator/kernel/lib sim
```

For a simulator: `../app/dev/ios-sim.sh UDID`. For a device, with Developer Mode on and your Apple account in
Xcode: `../app/dev/ios.sh UDID TEAM`. The app is 3.9 GB. With a free account it has to be installed again after 7 days.
Run on 29 Dec 2026 on an iPhone 17 Pro (iOS 27.2.1): it starts, evaluates the first cell of the matrix example, and takes 3.9 GB of memory.

## The app on Android

```sh
./build-lean-android.sh && ./build-kernel.sh android-arm64      # after the first two lines above
./pack-oleans.sh "$LEAN_PATH" Mathlib,CAS,LeanTikz,Hypermathica .work/pack/lib android
tar -C .work/pack --exclude .rebase --exclude .closure.txt -cf - lib | zstd -T0 -12 -o out/android-arm64/kernel.tar.zst
../app/dev/android.sh KEYSTORE ALIAS                            # signs with your key
```

The APK holds Mathlib compressed, and the app unpacks it on its first start.

`build-kernel.sh` compiles all of Mathlib and SymLean for the phone (6 to 8 minutes with six jobs on an M1 Max), so nothing
is interpreted. `smoke/kernel.c` tests the library without the app. Run on 29 Dec 2026, in the iPhone 16 Pro simulator
(iOS 18.3) and the Android 16 emulator: the app starts, loads Mathlib, and proves the matrix example.

## How it is built

1. `gen-c.sh` recompiles the 2484 modules of Init, Std and Lean with the released host compiler to
   get their C. For each one it compares the `.ir` (or `.olean`) produced on the side with the
   file in the release; all are byte-identical, so this is the release's own C.
2. `target.mk` cross-compiles that C, Lean's C++, GMP 6.3.0, libuv 1.53.0, mimalloc 3.4.5 and
   CaDiCaL 3.0.1 (the versions Lean pins). GMP stays on, as in the release, and the githash is the
   release's.
3. `patches/`: no OpenSSL (Lean only asks for its version number), process creation fails with
   "function not implemented" on iOS, no `system`, `free_sized` or `libproc.h`.

## What was run (29 Dec 2026)

M-series Mac, iPhone 16 Pro simulator (iOS 18.3) and an Android 16 emulator (4 KB pages, 6 GB),
other builds running. Each cell: `omega` proof, `#eval 2^100`, an interpreted `fib`, a failing
`decide`, a macro; with Lean an interpreted elaborator; with Mathlib `ring`, a matrix product, `simp`.
All gave the expected output, at `level := .exported`.

| import | files on disk (zstd -6) | iOS simulator, first / repeated | Android emulator, repeated |
|---|---|---|---|
| Init | 121 MB (30 MB) | 523 / 55 ms, 29 MB | 18 MB (434 ms, one run) |
| Lean (measured from the Lean + BVDecide pack) | 549 MB (125 MB) | 1.3 / 0.2 s, 38 MB | 0.1 s, 27 MB |
| Mathlib | 2.8 GB (712 MB) | 9-10 / 1.2 s, 131 MB | 0.8 s, 112 MB (8.5 s right after copying) |
| Mathlib + SymLean's `CAS` | 3.4 GB | 1.5 s, 150 MB (one run) | not run |

MB in the last two columns is memory charged to the process (iOS footprint; Android private dirty +
swap) after the import. Initialising Lean itself takes 22-30 ms, 170-400 ms the first time.

Also run: a Rust `main` linked to the shared library, on both; loading through `dlopen` without
`RTLD_GLOBAL` on Android, as an APK does.

**Not run:** a physical Android phone, or an iPhone with less memory; signing for a store; a 16 KB
page device (the library is aligned for it). The `iphoneos` build was only linked into a test program.

| | iphoneos | android-arm64 |
|---|---|---|
| shared library | 192 MB | 176 MB (stripped) |
| static libraries, together | 266 MB | 422 MB |

## Linking

Compile Lean-generated C (`lean -c`) with the target's clang and

    -I out/<target>/include -O3 -DNDEBUG -fPIC -fvisibility=hidden -ffunction-sections -fdata-sections
    -ffp-contract=off -fstack-clash-protection -DLEAN_EXPORTING
    iOS: -target arm64-apple-ios14.0[-simulator] -isysroot $(xcrun --sdk <sdk> --show-sdk-path)
    Android: --target=aarch64-linux-android28

`-DLEAN_EXPORTING` matters: the interpreter finds compiled code with `dlsym`.

* **Shared (simplest):** `-lleanshared`. It contains everything, C++ included (Android has libc++
  inside). An iOS app has to embed it as a signed framework; an APK takes it in `jniLibs/arm64-v8a`.
  On Android let your library depend on it; do not load it separately with `System.loadLibrary`, or
  Lean will not see your symbols.
* **Static, iOS:** `-Wl,-export_dynamic`, `-Wl,-force_load,` for each of `libInit.a libStd.a libLean.a
  libleancpp.a` and your own Lean code, then `libcadical.a libgmp.a libuv.a -lc++`. Set Xcode's
  **Strip Style to Non-Global Symbols** (`strip -x`): the default for apps removes the export table,
  and Mathlib then fails with "Could not find native implementation of external declaration".

Start-up order is in `smoke/smoke.c`. Run Lean on a thread of your own with a large stack (the test
uses 256 MB); an iOS main thread has 1 MB.

## Packed .olean files

Two things make the toolchain's files unsuitable as they are, both handled by `pack-oleans.sh`:

* Lean opens `.olean.private` and `.olean.server` of every module even if it does not need them. Given
  a `manifest.txt` it is told exactly which files to use (`readManifest` in `smoke/Smoke.lean`):
  2.8 GB instead of 7.9 GB for Mathlib. This works on the desktop too. `import all` is not possible.
* Each file wants to be mapped at an address hashed over 127 TB. Android kernels with 39-bit
  addresses have 0.5 TB, iOS less, and Lean then reads the file into memory: 527 MB instead of 27 MB
  for `import Lean` on the emulator. `rebase.c` moves the files to consecutive addresses from 32 GB
  (`sim`: 16 TB, because macOS ignores lower ones).

On an iPhone the 32 GB range should need the `com.apple.developer.kernel.extended-virtual-addressing`
entitlement. **This, and the iOS limits above, are untested assumptions**: check the "files mapped" line on a
device first. If it says 0, Mathlib will not fit in memory.

## Limits

* `bv_decide` fails on both: it starts a separate `cadical` program. (The CaDiCaL inside the library is
  only used by other code paths.)
* Keep one environment. A second import of the same files finds their addresses taken and copies them.
* Mathlib's size exceeds what a Play Store base download allows; plan for an asset pack or a download.
* API 28 lacks native thread-locals, so allocation should be somewhat slower than with `ANDROID_API=29` (not measured).
