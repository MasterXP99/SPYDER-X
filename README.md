<div align="center">
<img src="StartLogo.png" width="110" alt="SPYDER-X spider logo">

# SPYDER-X

A desktop browser for macOS, Windows and Linux. The macOS edition uses Swift and WebKit. Windows and Linux use a separate Qt WebEngine edition.

[Latest downloads](https://github.com/MasterXP99/SPYDER-X/releases/latest) · [Windows and Linux guide](CROSS-PLATFORM.md)
</div>

![Illustration of the SPYDER-X browser interface](browser-overview.svg)

*Interface illustration showing the tab strip, address bar, bookmarks bar and local start page.*

## Features

The following list describes the macOS edition. Windows and Linux feature details are in [CROSS-PLATFORM.md](CROSS-PLATFORM.md).

- Tabs with a visible tab strip, close buttons, and keyboard shortcuts
- Address/search bar, back/forward, reload and session restoration
- Bookmarks bar with Google and YouTube defaults, plus local history
- Private windows with temporary WebKit website storage
- Download manager with progress, estimated speed, cancel, open and reveal in Finder
- Download controls for directly viewed PDFs, audio and images
- Image and link download actions in the context menu
- Built-in ad blocker toggle, with limited coverage for YouTube display ads
- Page search, zoom, printing, sharing and Web Archive saving
- Local tab groups and a browser menu

## Install

- Windows x64: extract `SPYDER-X-Windows-x64.zip` and run `SPYDER-X.exe`.
- Linux x86-64: extract `SPYDER-X-Linux-x64.tar.gz` and run `SPYDER-X` in the extracted folder. A glibc-based desktop and compatible libraries are required.
- Keep the extracted application files together. Windows and Linux packages are unsigned.

### macOS

1. Download `SPYDER-X.dmg` from the [latest release](https://github.com/MasterXP99/SPYDER-X/releases/latest).
2. Open the disk image and drag **SPYDER-X** into **Applications**.
3. Launch SPYDER-X from Applications.

The installer targets Apple Silicon Macs running macOS 13 or later. The app is locally signed and has not been notarized by Apple. macOS may show a first-launch warning.

## Usage

| Action | Shortcut |
| --- | --- |
| New tab | Command–T |
| Close tab | Command–W |
| Reopen closed tab | Command–Shift–T |
| Address bar | Command–L |
| Private window | Command–Shift–N |
| Bookmark page | Command–D |
| Find in page | Command–F |
| Downloads | Command–Shift–J |

For a directly viewed PDF, audio file or image, use the **Download** button above the page. On an image or link, right-click and choose **Save image** or **Download linked file**. Downloads are saved in the macOS Downloads folder.

## Build from source

For Windows and Linux, see [CROSS-PLATFORM.md](CROSS-PLATFORM.md). The Windows/Linux edition does not yet include Chrome extensions or the macOS ad blocker.

### macOS

Requirements are an Apple Silicon Mac, macOS Command Line Tools with Swift, and Python 3.

```sh
./scripts/build.sh --app-only
```

The app is written to `dist/SPYDER-X.app`. To also create a disk image, run `./scripts/build.sh`.

## Project layout

- `Sources/` — browser interface, menu and download manager
- `Assets/` — local logo artwork
- `scripts/` — app and disk-image build scripts
- `docs/` — interface illustration
- `FEATURES.md` — feature inventory and future work

## Privacy and limitations

History, bookmarks and normal session data are stored locally in the user's Application Support folder. Private windows do not save browser history or sessions. Downloaded files remain on disk. Websites, search providers and network operators may still receive browsing requests.

This is an early WebKit-based browser. Chrome extensions, a password manager, automatic updates and notarized distribution are not included. Website compatibility and downloads depend on the site. YouTube in-stream ads are not reliably blocked.

## বাংলা ব্যবহার নির্দেশিকা

Apple Silicon Mac-এ Release থেকে DMG ডাউনলোড করে Applications-এ SPYDER-X কপি করুন। নতুন ট্যাবের জন্য Command–T এবং ঠিকানা বারের জন্য Command–L চাপুন। Downloads থেকে ফাইল খুলতে বা Finder-এ দেখতে পারবেন।
