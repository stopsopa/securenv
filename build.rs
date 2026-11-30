use std::process::Command;

fn main() {
    /*
     * Version is baked into the binary, so build script has to run again when its source changes.
     * (needed by test/test014 which builds binaries with different SECURENV_VERSION)
     */
    println!("cargo:rerun-if-env-changed=SECURENV_VERSION");
    println!("cargo:rerun-if-changed=.git/HEAD");
    println!("cargo:rerun-if-changed=.git/refs/tags");

    // If SECURENV_VERSION env var is explicitly provided, respect it (e.g. "dev" from compile.sh or tag from CI)
    if let Ok(val) = std::env::var("SECURENV_VERSION") {
        let trimmed = val.trim();
        if !trimmed.is_empty() {
            println!("cargo:rustc-env=SECURENV_BUILD_VERSION={trimmed}");
            return;
        }
    }

    // Try reading exact git tag
    let output = Command::new("git")
        .args(["describe", "--tags", "--exact-match"])
        .output();

    if let Ok(out) = output {
        if out.status.success() {
            let tag = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !tag.is_empty() {
                println!("cargo:rustc-env=SECURENV_BUILD_VERSION={tag}");
                return;
            }
        }
    }

    // Local / un-tagged fallback
    println!("cargo:rustc-env=SECURENV_BUILD_VERSION=dev");
}
