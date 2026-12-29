use std::path::PathBuf;
use std::process::Command;

fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("linux") {
        own_window();
    }
    // Unit-test executables also link native dialogs through screenshot Save As.
    // They do not receive Tauri's application manifest, so request Common Controls
    // v6 explicitly; the legacy DLL has no TaskDialogIndirect entry point.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        // whisper.cpp reads the CPU's name from the registry; whisper-rs-sys
        // asks for advapi32 only when the build machine runs Windows.
        println!("cargo:rustc-link-lib=advapi32");
        println!(
            "cargo:rustc-link-arg=/MANIFESTDEPENDENCY:type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'"
        );
    }
    // The exe manifest names the sparse package that lends it an identity (notifications need one).
    let windows =
        tauri_build::WindowsAttributes::new().app_manifest(include_str!("windows-app.manifest"));
    tauri_build::try_build(tauri_build::Attributes::new().windows_attributes(windows))
        .expect("failed to run tauri build script");
}

/// The small program in the terminal windows Openbar opens on Linux
/// (`src/linux/own_window.rs`). The app carries it inside: one file by itself,
/// with nothing but the standard library, so the compiler alone makes it.
fn own_window() {
    let source = "src/linux/own_window/helper.rs";
    println!("cargo:rerun-if-changed={source}");
    let given = |name: &str| std::env::var_os(name).unwrap_or_else(|| panic!("no {name}"));
    let mut compiler = Command::new(given("RUSTC"));
    compiler
        .args(["--edition=2024", "--crate-name=openbar_window"])
        .args(["-Copt-level=s", "-Clto=fat", "-Ccodegen-units=1"])
        .args(["-Cpanic=abort", "-Cstrip=symbols"])
        .arg("--target")
        .arg(given("TARGET"))
        .arg("-o")
        .arg(PathBuf::from(given("OUT_DIR")).join("openbar-window"))
        .arg(source);
    if let Ok(linker) = std::env::var("RUSTC_LINKER") {
        compiler.arg(format!("-Clinker={linker}"));
    }
    let made = compiler.status();
    assert!(
        made.as_ref().is_ok_and(|status| status.success()),
        "{source}: {made:?}"
    );
}
