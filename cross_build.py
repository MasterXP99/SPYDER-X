"""Build a native one-directory bundle on Windows or Linux."""
import os
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parent
os.chdir(root)
if sys.platform not in ("win32", "linux"):
    raise SystemExit("Build on Windows or Linux for the matching target.")
subprocess.run([
    sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean",
    "--windowed", "--name", "SPYDER-X", "--add-data",
    "StartLogo.png" + os.pathsep + ".", "cross_browser.py"
], check=True)
out = root / "packages"
out.mkdir(exist_ok=True)
name = "SPYDER-X-Windows-x64" if sys.platform == "win32" else "SPYDER-X-Linux-x64"
shutil.make_archive(str(out / name), "zip" if sys.platform == "win32" else "gztar",
                    root_dir=root / "dist", base_dir="SPYDER-X")
print("Package created in", out)
