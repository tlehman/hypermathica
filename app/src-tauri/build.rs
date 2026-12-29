fn main() {
    // on phones the kernel is a library (../../mobile/build-kernel.sh)
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap();
    let out = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../mobile/out");
    if os == "ios" {
        let sim = std::env::var("TARGET").unwrap().ends_with("sim");
        println!("cargo:rustc-link-search=framework={}", out.join(if sim { "iphonesimulator" } else { "iphoneos" }).display());
        println!("cargo:rustc-link-lib=framework=hyperkernel");
    }
    if os == "android" {
        println!("cargo:rustc-link-search=native={}", out.join("android-arm64").display());
        println!("cargo:rustc-link-lib=dylib=hyperkernel");
        // the size stands for the version of the module files
        let pack = out.join("android-arm64/kernel.tar.zst");
        println!("cargo:rerun-if-changed={}", pack.display());
        println!("cargo:rustc-env=HM_PACK={}", std::fs::metadata(&pack).map_or(0, |m| m.len()));
    }
    tauri_build::build()
}
