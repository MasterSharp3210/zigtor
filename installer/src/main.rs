#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::{fs, path::PathBuf};

use eframe::egui;

const EMBEDDED_ZIGTOR: &[u8] = include_bytes!("../../zig-out/bin/zigtor.exe");

struct InstallerApp {
    status: String,
    install_path: String,
}

impl Default for InstallerApp {
    fn default() -> Self {
        Self {
            status: String::new(),
            install_path: default_install_dir()
                .map(|path| path.to_string_lossy().into_owned())
                .unwrap_or_default(),
        }
    }
}

impl eframe::App for InstallerApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        egui::CentralPanel::default().show(ctx, |ui| {
            ui.heading("Zigtor Installer");
            ui.add_space(8.0);

            ui.label("Install Zigtor and add its directory to the current user's %PATH%");
            ui.add_space(12.0);
            ui.horizontal(|ui| {
                ui.label("Install location:");
                ui.text_edit_singleline(&mut self.install_path);
            });
            ui.add_space(8.0);

            if ui.button("Install").clicked() {
                match install_to(PathBuf::from(&self.install_path)) {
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

fn default_install_dir() -> Result<PathBuf, String> {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .map(|path| path.join("Zigtor"))
        .ok_or_else(|| "LOCALAPPDATA is unavailable".to_string())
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

fn install_to(destination_dir: PathBuf) -> Result<PathBuf, String> {
    if destination_dir.as_os_str().is_empty() {
        return Err("Install location cannot be empty".to_string());
    }
    fs::create_dir_all(&destination_dir).map_err(|error| error.to_string())?;
    fs::write(destination_dir.join("zigtor.exe"), EMBEDDED_ZIGTOR)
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
