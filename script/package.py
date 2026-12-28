"""Package only the nine expected bundle files, with no machine-specific ZIP metadata."""

from hashlib import sha256
from pathlib import Path
import os
import plistlib
import stat
import subprocess
import sys
import tempfile
import zipfile


APP = "Vasche Network Monitor.app"
PANEL = "Contents/Helpers/MonitorPanel.app/"
COMMON = ("Contents/Info.plist", "Contents/_CodeSignature/CodeResources",
          "Contents/Resources/AppIcon.icns")
EXECUTABLES = {"Contents/MacOS/NetworkMonitor", PANEL + "Contents/MacOS/MonitorPanel"}
EXAMPLE = PANEL + "Contents/Resources/demo.json"
FILES = set(COMMON) | {PANEL + s for s in COMMON} | EXECUTABLES | {EXAMPLE}


def require(test):
    if not test:
        raise SystemExit("Package validation failed")


def validate(app):
    require(app.name == APP and app.is_dir() and not app.is_symlink())
    paths = list(app.rglob("*"))
    require(all(not entry.is_symlink() and (entry.is_dir() or entry.is_file()) for entry in paths))
    require({str(entry.relative_to(app)) for entry in paths if entry.is_file()} == FILES)
    require((app / EXAMPLE).read_bytes() == Path("Examples/demo.json").read_bytes())
    for prefix in ("", PANEL):
        info = plistlib.loads((app / prefix / COMMON[0]).read_bytes())
        require(info["CFBundleShortVersionString"] == "0.4.0")
        require(info["CFBundleVersion"] == "4")
        require(info["LSMinimumSystemVersion"] == "14.0")
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep",
                        "--all-architectures", app / prefix], check=True)
    for executable in EXECUTABLES:
        path = app / executable
        require(os.access(path, os.X_OK))
        archs = subprocess.check_output(["/usr/bin/lipo", "-archs", path]).split()
        require(sorted(archs) == [b"arm64", b"x86_64"])
        raw = path.read_bytes()
        for value in (str(Path.home()), str(Path.cwd()), "/var/folders/"):
            if len(value) > 1:
                require(value.encode() not in raw)
    subprocess.run([app / "Contents/MacOS/NetworkMonitor", "--check-signature"], check=True)


def package(app, output):
    validate(app)
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as stage:
        folder = Path(stage).resolve()
        target = folder / "Vasche-Network-Monitor-0.4.0-universal.zip"
        with zipfile.ZipFile(target, "x", compression=zipfile.ZIP_DEFLATED) as archive:
            for name in sorted(FILES):
                info = zipfile.ZipInfo(APP + "/" + name, date_time=(2026, 12, 28, 0, 0, 0))
                info.create_system = 3
                mode = 0o755 if name in EXECUTABLES else 0o644
                info.external_attr = (stat.S_IFREG | mode) << 16
                archive.writestr(info, (app / name).read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
        # Exercise the same archived app in a system temporary directory too.
        with tempfile.TemporaryDirectory() as test_dir:
            unpacked = Path(test_dir).resolve()
            subprocess.run(["/usr/bin/ditto", "-x", "-k", target, unpacked], check=True)
            validate(unpacked / APP)
        digest = sha256(target.read_bytes()).hexdigest()
        sums = folder / "SHA256SUMS.txt"
        sums.write_text(digest + "  " + target.name + "\n", encoding="ascii")
        os.replace(target, output / target.name)
        os.replace(sums, output / sums.name)
        print("Verified Universal 2 ZIP", digest)


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]))
