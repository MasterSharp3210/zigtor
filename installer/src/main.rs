#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, exit},
};

use eframe::egui;

const EMBEDDED_ZIGTOR: &[u8] = include_bytes!("../../zig-out/bin/zigtor.exe");
const APP_NAME: &str = "Zigtor";
const REG_UNINSTALL: &str = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\Zigtor";
const REG_INSTALL: &str = r"Software\Zigtor";

struct InstallerApp {
    status: String,
    install_path: String,
    confirm_uninstall: bool,
}

impl Default for InstallerApp {
    fn default() -> Self {
        Self {
            status: String::new(),
            install_path: default_install_dir()
                .map(|path| path.to_string_lossy().into_owned())
                .unwrap_or_default(),
            confirm_uninstall: false,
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

            ui.horizontal(|ui| {
                if ui.button("Install").clicked() {
                    match install_to(PathBuf::from(&self.install_path)) {
                        Ok(path) => self.status = format!("Installed in {}", path.display()),
                        Err(error) => self.status = format!("Error: {error}"),
                    }
                    ctx.request_repaint();
                }
                if ui.button("Repair").clicked() {
                    match repair_install() {
                        Ok(path) => {
                            self.status = format!("Repaired installation in {}", path.display())
                        }
                        Err(error) => self.status = format!("Error: {error}"),
                    }
                    ctx.request_repaint();
                }
            });

            ui.separator();
            if self.confirm_uninstall {
                ui.label("Remove Zigtor and its user registration?");
                ui.horizontal(|ui| {
                    if ui.button("Yes, uninstall").clicked() {
                        match uninstall_application() {
                            Ok(()) => self.status = "Zigtor was uninstalled.".to_string(),
                            Err(error) => self.status = format!("Error: {error}"),
                        }
                        self.confirm_uninstall = false;
                        ctx.request_repaint();
                    }
                    if ui.button("Cancel").clicked() {
                        self.confirm_uninstall = false;
                    }
                });
            } else if ui.button("Uninstall").clicked() {
                self.confirm_uninstall = true;
            }

            ui.add_space(8.0);
            ui.separator();
            ui.label(&self.status);
        });
    }
}

fn default_install_dir() -> Result<PathBuf, String> {
    env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .map(|path| path.join(APP_NAME))
        .ok_or_else(|| "LOCALAPPDATA is unavailable".to_string())
}

#[cfg(windows)]
fn add_to_user_path(directory: &Path) -> Result<(), String> {
    use winreg::HKEY;
    use winreg::enums::{HKEY_CURRENT_USER, KEY_READ, KEY_WRITE};

    let (key, _) = winreg::RegKey::predef(HKEY_CURRENT_USER)
        .create_subkey_with_flags(r"Environment", KEY_READ | KEY_WRITE)
        .map_err(|error| error.to_string())?;

    let current: String = key.get_value("Path").unwrap_or_default();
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

    let _ = HKEY::from(HKEY_CURRENT_USER);
    broadcast_environment_change();
    Ok(())
}

#[cfg(not(windows))]
fn add_to_user_path(_directory: &Path) -> Result<(), String> {
    Err("The installer supports Windows only".to_string())
}

#[cfg(windows)]
fn remove_from_user_path(directory: &Path) -> Result<(), String> {
    use winreg::enums::{HKEY_CURRENT_USER, KEY_READ, KEY_WRITE};

    let (key, _) = winreg::RegKey::predef(HKEY_CURRENT_USER)
        .create_subkey_with_flags(r"Environment", KEY_READ | KEY_WRITE)
        .map_err(|error| error.to_string())?;
    let current: String = key.get_value("Path").unwrap_or_default();
    let directory = directory.to_string_lossy();
    let mut entries: Vec<&str> = current
        .split(';')
        .map(str::trim)
        .filter(|entry| !entry.is_empty())
        .filter(|entry| !entry.eq_ignore_ascii_case(directory.trim()))
        .collect();

    if entries.len()
        != current
            .split(';')
            .filter(|entry| !entry.trim().is_empty())
            .count()
    {
        let new_path = entries.join(";");
        entries.clear();
        key.set_value("Path", &new_path)
            .map_err(|error| error.to_string())?;
        broadcast_environment_change();
    }
    Ok(())
}

#[cfg(not(windows))]
fn remove_from_user_path(_directory: &Path) -> Result<(), String> {
    Err("The installer supports Windows only".to_string())
}

#[cfg(windows)]
fn broadcast_environment_change() {
    type HWnd = isize;
    #[link(name = "user32")]
    unsafe extern "system" {
        fn SendMessageTimeoutW(
            hwnd: HWnd,
            msg: u32,
            wparam: usize,
            lparam: isize,
            flags: u32,
            timeout: u32,
            result: *mut usize,
        ) -> isize;
    }

    const HWND_BROADCAST: HWnd = 0xffff;
    const WM_SETTINGCHANGE: u32 = 0x001A;
    const SMTO_ABORTIFHUNG: u32 = 0x0002;
    let mut result = 0usize;
    let environment: Vec<u16> = "Environment\0".encode_utf16().collect();
    unsafe {
        SendMessageTimeoutW(
            HWND_BROADCAST,
            WM_SETTINGCHANGE,
            0,
            environment.as_ptr() as isize,
            SMTO_ABORTIFHUNG,
            5000,
            &mut result,
        );
    }
}

#[cfg(windows)]
fn register_install(destination: &Path) -> Result<(), String> {
    use winreg::enums::{HKEY_CURRENT_USER, KEY_READ, KEY_WRITE};

    let hkcu = winreg::RegKey::predef(HKEY_CURRENT_USER);
    let (uninstall, _) = hkcu
        .create_subkey_with_flags(REG_UNINSTALL, KEY_READ | KEY_WRITE)
        .map_err(|error| error.to_string())?;
    let uninstaller = destination.join("zigtor-uninstaller.exe");
    let uninstaller_arg = format!("\"{}\" /uninstall", uninstaller.display());

    uninstall
        .set_value("DisplayName", &APP_NAME)
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value("DisplayVersion", &env!("CARGO_PKG_VERSION"))
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value("Publisher", &"Zigtor")
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value(
            "InstallLocation",
            &destination.to_string_lossy().to_string(),
        )
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value(
            "DisplayIcon",
            &destination.join("zigtor.exe").to_string_lossy().to_string(),
        )
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value("UninstallString", &uninstaller_arg)
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value(
            "QuietUninstallString",
            &format!("\"{}\" /silent /uninstall", uninstaller.display()),
        )
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value("NoModify", &1u32)
        .map_err(|error| error.to_string())?;
    uninstall
        .set_value("NoRepair", &0u32)
        .map_err(|error| error.to_string())?;

    let (install, _) = hkcu
        .create_subkey_with_flags(REG_INSTALL, KEY_READ | KEY_WRITE)
        .map_err(|error| error.to_string())?;
    install
        .set_value(
            "InstallLocation",
            &destination.to_string_lossy().to_string(),
        )
        .map_err(|error| error.to_string())?;
    install
        .set_value("Version", &env!("CARGO_PKG_VERSION"))
        .map_err(|error| error.to_string())?;
    Ok(())
}

#[cfg(not(windows))]
fn register_install(_destination: &Path) -> Result<(), String> {
    Err("The installer supports Windows only".to_string())
}

#[cfg(windows)]
fn registered_install_dir() -> Option<PathBuf> {
    use winreg::enums::HKEY_CURRENT_USER;
    let hkcu = winreg::RegKey::predef(HKEY_CURRENT_USER);
    let key = hkcu.open_subkey(REG_INSTALL).ok()?;
    let value: String = key.get_value("InstallLocation").ok()?;
    (!value.is_empty()).then(|| PathBuf::from(value))
}

#[cfg(not(windows))]
fn registered_install_dir() -> Option<PathBuf> {
    None
}

fn source_binary() -> Result<Vec<u8>, String> {
    let args: Vec<String> = env::args().skip(1).collect();
    for arg in &args {
        if let Some(path) = arg.strip_prefix("--source=") {
            let path = PathBuf::from(path);
            if path.is_file() {
                return fs::read(path).map_err(|error| error.to_string());
            }
            return Err(format!("Source binary not found: {}", path.display()));
        }
    }
    if let Some(path) = args
        .first()
        .filter(|arg| !arg.starts_with('/') && !arg.starts_with('-'))
        .map(PathBuf::from)
        .filter(|path| path.is_file())
    {
        fs::read(path).map_err(|error| error.to_string())
    } else {
        Ok(EMBEDDED_ZIGTOR.to_vec())
    }
}

fn install_to(destination_dir: PathBuf) -> Result<PathBuf, String> {
    if destination_dir.as_os_str().is_empty() {
        return Err("Install location cannot be empty".to_string());
    }
    fs::create_dir_all(&destination_dir).map_err(|error| error.to_string())?;
    fs::write(destination_dir.join("zigtor.exe"), source_binary()?)
        .map_err(|error| error.to_string())?;

    let uninstaller = env::current_exe().map_err(|error| error.to_string())?;
    let uninstaller_destination = destination_dir.join("zigtor-uninstaller.exe");
    if uninstaller != uninstaller_destination {
        fs::copy(&uninstaller, &uninstaller_destination).map_err(|error| error.to_string())?;
    }
    add_to_user_path(&destination_dir)?;
    register_install(&destination_dir)?;
    Ok(destination_dir)
}

fn repair_install() -> Result<PathBuf, String> {
    let destination = registered_install_dir()
        .or_else(|| default_install_dir().ok())
        .ok_or_else(|| "Zigtor is not installed".to_string())?;
    install_to(destination)
}

#[cfg(windows)]
fn unregister_install(destination: &Path) {
    use winreg::enums::HKEY_CURRENT_USER;
    let hkcu = winreg::RegKey::predef(HKEY_CURRENT_USER);
    let _ = hkcu.delete_subkey(REG_INSTALL);
    let _ = hkcu.delete_subkey(REG_UNINSTALL);
    let _ = remove_from_user_path(destination);
}

#[cfg(not(windows))]
fn unregister_install(_destination: &Path) {}

fn uninstall_application() -> Result<(), String> {
    let destination =
        registered_install_dir().ok_or_else(|| "Zigtor is not installed".to_string())?;

    let current = env::current_exe().map_err(|error| error.to_string())?;
    let is_installed_copy = current.starts_with(&destination);
    if is_installed_copy {
        #[cfg(windows)]
        start_uninstall_helper(&destination)?;
        #[cfg(not(windows))]
        return Err("The installer supports Windows only".to_string());
        return Ok(());
    }

    unregister_install(&destination);
    remove_install_files(&destination)?;
    Ok(())
}

#[cfg(windows)]
fn start_uninstall_helper(destination: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;

    let temp_dir = env::temp_dir();
    let helper = temp_dir.join(format!("zigtor-uninstaller-{}.exe", std::process::id()));
    fs::copy(
        env::current_exe().map_err(|error| error.to_string())?,
        &helper,
    )
    .map_err(|error| error.to_string())?;

    Command::new(&helper)
        .arg("/uninstall-helper")
        .arg("--install-location")
        .arg(destination)
        .creation_flags(0x08000000)
        .spawn()
        .map_err(|error| error.to_string())?;
    Ok(())
}

fn remove_install_files(destination: &Path) -> Result<(), String> {
    for name in ["zigtor.exe", "zigtor-uninstaller.exe"] {
        let file = destination.join(name);
        if file.exists() {
            fs::remove_file(&file)
                .map_err(|error| format!("Failed to remove {}: {error}", file.display()))?;
        }
    }
    match fs::remove_dir(destination) {
        Ok(()) => {}
        Err(error) if error.kind() == std::io::ErrorKind::DirectoryNotEmpty => {}
        Err(error) => {
            return Err(format!(
                "Failed to remove {}: {error}",
                destination.display()
            ));
        }
    }
    Ok(())
}

fn run_cli() -> Option<Result<(), String>> {
    let args: Vec<String> = env::args().skip(1).collect();
    let silent = args.iter().any(|arg| {
        matches!(
            arg.to_ascii_lowercase().as_str(),
            "/silent" | "/s" | "--silent" | "--quiet"
        )
    });
    let uninstall = args.iter().any(|arg| {
        matches!(
            arg.to_ascii_lowercase().as_str(),
            "/uninstall" | "--uninstall"
        )
    });
    let repair = args
        .iter()
        .any(|arg| matches!(arg.to_ascii_lowercase().as_str(), "/repair" | "--repair"));
    let helper = args
        .iter()
        .any(|arg| arg.eq_ignore_ascii_case("/uninstall-helper"));

    if helper {
        let location_index = args.iter().position(|arg| arg == "--install-location");
        let destination = location_index
            .and_then(|index| args.get(index + 1))
            .map(PathBuf::from);
        if let Some(destination) = destination {
            unregister_install(&destination);
            let result = remove_install_files(&destination);
            exit(match &result {
                Ok(()) => 0,
                Err(_) => 1,
            });
        }
        return Some(Err("Missing install location".to_string()));
    }
    if uninstall {
        return Some(uninstall_application());
    }
    if repair {
        return Some(repair_install().map(|_| ()));
    }
    if silent {
        let destination = args
            .iter()
            .find_map(|arg| arg.strip_prefix("--install-path="))
            .map(PathBuf::from)
            .or_else(|| default_install_dir().ok());
        return Some(match destination {
            Some(destination) => install_to(destination).map(|_| ()),
            None => Err("LOCALAPPDATA is unavailable".to_string()),
        });
    }
    None
}

fn main() -> eframe::Result<()> {
    if let Some(result) = run_cli() {
        return match result {
            Ok(()) => Ok(()),
            Err(_error) => {
                #[cfg(debug_assertions)]
                eprintln!("{_error}");
                exit(1);
            }
        };
    }

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([520.0, 300.0])
            .with_resizable(false),
        ..Default::default()
    };

    eframe::run_native(
        "Zigtor Installer",
        options,
        Box::new(|_cc| Ok(Box::<InstallerApp>::default())),
    )
}
