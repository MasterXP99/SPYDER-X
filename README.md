<div align="center">
<img src="StartLogo.png" width="110" alt="SPYDER-X spider logo">

# SPYDER-X

A native macOS browser for Apple Silicon, built with Swift, AppKit and system WebKit.

[Download the latest macOS installer](https://github.com/MasterXP99/SPYDER-X/releases/latest/download/SPYDER-X.dmg) · [All releases](https://github.com/MasterXP99/SPYDER-X/releases)
</div>

![Illustration of the SPYDER-X browser interface](browser-overview.svg)

*Interface illustration showing the tab strip, address bar, bookmarks bar and local start page.*

## Features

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

Requirements are an Apple Silicon Mac, macOS Command Line Tools with Swift, and Python 3.

```sh
./build.sh --app-only
```

The app is written to `dist/SPYDER-X.app`. To also create a disk image, run `./build.sh`.

## Project layout

- `main.swift`, `BrowserMenu.swift`, `Downloads.swift` — browser interface, menu and download manager
- `StartLogo.png`, `browser-overview.svg` — logo and interface illustration
- `build.sh`, `icon.swift`, `make_icns.py` — app and disk-image build scripts
- `FEATURES.md` — feature inventory and future work

## Privacy and limitations

History, bookmarks and normal session data are stored locally in the user's Application Support folder. Private windows do not save browser history or sessions. Downloaded files remain on disk. Websites, search providers and network operators may still receive browsing requests.

This is an early WebKit-based browser. Chrome extensions, a password manager, automatic updates and notarized distribution are not included. Website compatibility and downloads depend on the site. YouTube in-stream ads are not reliably blocked.

## বাংলা ব্যবহার নির্দেশিকা

Apple Silicon Mac-এ Release থেকে DMG ডাউনলোড করে Applications-এ SPYDER-X কপি করুন। নতুন ট্যাবের জন্য Command–T এবং ঠিকানা বারের জন্য Command–L চাপুন। Downloads থেকে ফাইল খুলতে বা Finder-এ দেখতে পারবেন।
