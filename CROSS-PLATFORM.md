# SPYDER-X for Windows and Linux

The Windows/Linux edition is a separate Qt WebEngine desktop implementation. It shares the SPYDER-X logo and core browsing features with the macOS edition.

## Packages

Windows x64 builds are ZIP archives containing the SPYDER-X application folder. Extract the whole folder and run SPYDER-X.exe. Linux x86-64 builds are tar.gz archives. Extract the archive and run the SPYDER-X executable inside its folder. Keep the accompanying files alongside the executable.

The Linux package targets a glibc-based desktop distribution. Compatibility depends on system libraries and desktop environment. ARM builds are not included.

## Features

- Tabs, address/search bar, back/forward, reload and new windows
- Bookmarks, local history and session restoration
- Private windows with temporary WebEngine profiles
- Downloads with estimated speed, progress, cancel, open and reveal in folder
- Direct media download and context-menu download actions
- Find, zoom, print and saved tab groups

The macOS edition remains a separate Swift/WebKit application. Chrome extensions, the macOS ad blocker and other platform-specific features are not yet available in this edition. Media playback and PDF support depend on the WebEngine build and site.

## Build on the target operating system

Install Python 3.12, then run from the repository directory.

~~~sh
python -m pip install -r cross_requirements.txt
python cross_build.py
~~~

Packages appear in `packages/`. The GitHub Actions workflow also builds Windows x64 and Linux x86-64 archives as workflow artifacts.

## Distribution notes

The packages include Qt and Python components with their own licenses. Review the included dependency licenses and Qt for Python distribution terms before redistribution. The builds are not code-signed. Test on the target operating system before production use.
