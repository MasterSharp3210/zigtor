#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::{fs, path::PathBuf};

use eframe::egui;

#[derive(Default)]
struct InstallerApp {
    status: String,
}

impl eframe::App for InstallerApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        egui::CentralPanel::default().show(ctx, |ui| {
            ui.heading("Zigtor Installer");
            ui.add_space(8.0);

            ui.label("Install Zigtor and add its directory to the current user's %PATH%");
            ui.add_space(12.0);

            if ui.button("Install").clicked() {
                match install() {
                    Ok(path) => {
                        self.status = format!("Installed in {}", path.display());
                    }
                    Err(error) => self.status = format!("Error: {error}"),
                }
                ctx.request_repaint();
            }

            ui.separator();
            ui.label(&self.status);
        });
    }
}

fn install_dir() -> Result<PathBuf, String> {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .map(|path| path.join("Zigtor"))
        .ok_or_else(|| "LOCALAPPDATA is unavailable".to_string())
}

fn find_editor_binary() -> Result<PathBuf, String> {
    if let Some(path) = std::env::args().nth(1) {
        return Ok(PathBuf::from(path));
    }

    let candidates = [
        PathBuf::from("zigtor.exe"),
        PathBuf::from("../zig-out/bin/zigtor.exe"),
        PathBuf::from("zig-out/bin/zigtor.exe"),
    ];

    candidates
        .iter()
        .find(|path| path.is_file())
        .cloned()
        .ok_or_else(|| "zigtor.exe was not found: run `zig build` first".to_string())
}

#[cfg(windows)]
fn add_to_user_path(directory: &std::path::Path) -> Result<(), String> {
    use std::process::Command;
    use winreg::enums::{HKEY_CURRENT_USER, KEY_READ, KEY_WRITE};
    use winreg::HKEY;

    let hkcu = HKEY::from(HKEY_CURRENT_USER);
    let (key, disposition) = winreg::RegKey::predef(HKEY_CURRENT_USER)
        .create_subkey_with_flags(
            r"Environment",
            KEY_READ | KEY_WRITE,
        )
        .map_err(|error| error.to_string())?;

    let current: String = key
        .get_value("Path")
        .unwrap_or_default();

    let directory = directory.to_string_lossy();
    let already_present = current
        .split(';')
        .any(|entry| entry.trim().eq_ignore_ascii_case(directory.trim()));

    if !already_present {
        let new_path = if current.trim().is_empty() {
            directory.to_string()
        } else {
            format!("{current};{directory}")
        };
        key.set_value("Path", &new_path)
            .map_err(|error| error.to_string())?;
    }

    // Notify applications that the environment changed.
    let _ = Command::new("cmd")
        .args(["/C", "setx", "ZIGTOR_INSTALL", "1"])
        .status();
    let _ = disposition;
    let _ = hkcu;

    Ok(())
}

#[cfg(not(windows))]
fn add_to_user_path(_directory: &std::path::Path) -> Result<(), String> {
    Err("The installer supports Windows only".to_string())
}

fn install() -> Result<PathBuf, String> {
    let editor = find_editor_binary()?;
    let destination_dir = install_dir()?;
    fs::create_dir_all(&destination_dir).map_err(|error| error.to_string())?;
    fs::copy(&editor, destination_dir.join("zigtor.exe"))
        .map_err(|error| error.to_string())?;
    add_to_user_path(&destination_dir)?;
    Ok(destination_dir)
}

fn main() -> eframe::Result<()> {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([520.0, 260.0])
            .with_resizable(false),
        ..Default::default()
    };

    eframe::run_native(
        "Zigtor Installer",
        options,
        Box::new(|_cc| Ok(Box::<InstallerApp>::default())),
    )
}
