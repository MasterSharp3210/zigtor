use std::{path::PathBuf, process::Command};

fn find_zig() -> Option<PathBuf> {
    if let Ok(output) = Command::new("where.exe").arg("zig").output() {
        if output.status.success() {
            if let Ok(text) = String::from_utf8(output.stdout) {
                if let Some(path) = text.lines().next() {
                    let path = PathBuf::from(path.trim());
                    if path.is_file() {
                        return Some(path);
                    }
                }
            }
        }
    }

    let local_app_data = std::env::var_os("LOCALAPPDATA")?;
    let packages = PathBuf::from(local_app_data)
        .join("Microsoft")
        .join("WinGet")
        .join("Packages");

    let mut candidates = Vec::new();
    collect_zig_executables(&packages, &mut candidates);
    candidates.sort();
    candidates.last().cloned()
}

fn collect_zig_executables(directory: &PathBuf, candidates: &mut Vec<PathBuf>) {
    let entries = match std::fs::read_dir(directory) {
        Ok(entries) => entries,
        Err(_) => return,
    };

    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_zig_executables(&path, candidates);
        } else if path.file_name().and_then(|name| name.to_str()) == Some("zig.exe") {
            candidates.push(path);
        }
    }
}

fn main() {
    println!("cargo:rerun-if-changed=../src");
    println!("cargo:rerun-if-changed=../build.zig");
    println!("cargo:rerun-if-changed=../build.zig.zon");

    let workspace = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..");
    let zig = find_zig().expect(
        "Zig was not found. Install it with `winget install --id zig.zig --exact`, then open a new terminal.",
    );

    let status = Command::new(zig)
        .arg("build")
        .arg("-Doptimize=ReleaseSafe")
        .current_dir(workspace)
        .status()
        .expect("Failed to launch Zig");

    if !status.success() {
        panic!("Zig build failed");
    }
}
