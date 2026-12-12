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
