# Zigtor

Zigtor is a terminal text editor written in Zig, with a GUI installer written in Rust.

## Requirements

- Windows 10/11
- Zig 0.17+
- Rust 1.85+

## Build the editor

```powershell
zig build -Doptimize=ReleaseSafe
```

The binary is created in `zig-out\bin\zigtor.exe`.

## Build the installer

Build the editor first, then run:

```powershell
cargo build --manifest-path installer\Cargo.toml --release
```

The executable is created in `target\release\zigtor-installer.exe`.

`installer/build.rs` automatically builds `zig-out\bin\zigtor.exe` first and embeds it into the Rust installer. The resulting installer is a standalone bundle and no external editor binary is required.

## Installation

Start `zigtor-installer.exe`. You can also pass the editor binary explicitly:

```powershell
.\target\release\zigtor-installer.exe .\zig-out\bin\zigtor.exe
```

The installer copies Zigtor to `%LOCALAPPDATA%\Zigtor` and adds that directory to the current user's `Path`.

Silent install and maintenance commands:

```powershell
# Silent install
.\target\release\zigtor-installer.exe /silent

# Silent install to a custom location
.\target\release\zigtor-installer.exe /silent --install-path="D:\Tools\Zigtor"

# Repair the registered installation
.\target\release\zigtor-installer.exe /repair

# Silent uninstall
.\target\release\zigtor-installer.exe /silent /uninstall
```

The GUI also provides **Repair** and confirmed **Uninstall** actions. Installation and maintenance commands use the Windows installer subsystem and do not open a terminal window.

## Usage

Open a new terminal and run:

```powershell
zigtor file-name.txt
```

Available shortcuts:

- `Ctrl+S` save
- `Ctrl+C` copy
- `Ctrl+X` cut
- `Ctrl+V` paste
- `Ctrl+Z` undo
- `Ctrl+Y` redo
- `Ctrl+A` select all
- `Ctrl+F` find
- `Ctrl+Q` quit
