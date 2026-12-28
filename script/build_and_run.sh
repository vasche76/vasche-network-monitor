#!/bin/bash
# Build from a clean checkout. Never install a login item or stop an existing app.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
  run|--verify|--build-only|--preview|--release) ;;
  *) echo "Usage: $0 [--build-only|--verify|--preview|--release]" >&2; exit 64 ;;
esac
machine=$(uname -m)
arch="${ARCH:-$machine}"
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported CPU" >&2; exit 64 ;; esac
if [[ "$arch" != "$machine" && "$mode" != --build-only ]]; then
  echo 'Use --build-only for another CPU.' >&2; exit 64
fi
if [[ "$mode" == --release ]]; then arch=universal; fi
umask 077
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/build.XXXXXXXX")
app="$stage/Vasche Network Monitor.app"
panel="$app/Contents/Helpers/MonitorPanel.app"
target="$PWD/.build/$arch/Vasche Network Monitor.app"
# Some Command Line Tools installs define SwiftBridging in two module maps.
# Mask the duplicate only for these compiler invocations. Leave the SDK untouched.
flags=(-swift-version 5 -parse-as-library)
mapdir=/Library/Developer/CommandLineTools/usr/include/swift
if [[ "$(xcrun -f swiftc)" == /Library/Developer/CommandLineTools/* ]] &&
   [[ -f "$mapdir/bridging.modulemap" && -f "$mapdir/module.modulemap" ]] &&
   grep -Eq '^[[:space:]]*module[[:space:]]+SwiftBridging[[:space:]]*[{]' "$mapdir/bridging.modulemap" &&
   grep -Eq '^[[:space:]]*module[[:space:]]+SwiftBridging[[:space:]]*[{]' "$mapdir/module.modulemap"; then
  printf '%s\n' '// SwiftBridging is provided by bridging.modulemap.' >"$stage/empty.modulemap"
  /usr/bin/python3 -IBS - "$mapdir" "$stage" <<'PY'
import json
from pathlib import Path
import sys
maps, build = map(Path, sys.argv[1:])
overlay = {"version": 0, "roots": [{"type": "file", "name": str(maps / "module.modulemap"),
                                    "external-contents": str(build / "empty.modulemap")}]}
(build / "map.json").write_text(json.dumps(overlay), encoding="utf-8")
PY
  flags+=(-vfsoverlay "$stage/map.json" -Xcc -ivfsoverlay -Xcc "$stage/map.json")
fi
compile() {
  xcrun swiftc "${flags[@]}" -target "$arch-apple-macosx14.0" \
    -whole-module-optimization -O -file-prefix-map "$PWD=." -module-cache-path "$PWD/.build/cache" "$@"
}
build_binary() {
  local output="$1"
  shift
  if [[ "$arch" == universal ]]; then
    (arch=x86_64; compile "$@" -o "$output.x86_64")
    (arch=arm64; compile "$@" -o "$output.arm64")
    xcrun lipo -create "$output.x86_64" "$output.arm64" -output "$output"
    rm "$output.x86_64" "$output.arm64"
    xcrun lipo "$output" -verify_arch x86_64 arm64
  else
    compile "$@" -o "$output"
  fi
}
plist() {
  cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$2</string>
  <key>CFBundleIdentifier</key><string>$3</string>
  <key>CFBundleName</key><string>$4</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
  <key>CFBundleShortVersionString</key><string>0.4.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
  plutil -lint "$1/Contents/Info.plist"
}
sign() {
  codesign --force --sign - --timestamp=none --options runtime "$1"
  codesign --verify --strict --deep --all-architectures "$1"
}
if [[ "$mode" == --preview ]]; then
  compile Sources/Core/*.swift Sources/App/Card.swift Sources/App/Setup.swift Tests/Preview.swift -o "$stage/preview"
  mkdir -p docs
  TZ=UTC "$stage/preview" -AppleLanguages '(en)'
  TZ=UTC "$stage/preview" -AppleLanguages '(ru)'
  "$stage/preview" --setup -AppleLanguages '(en)'
  "$stage/preview" --setup -AppleLanguages '(ru)'
  exit 0
fi
if [[ "$mode" == --verify || "$mode" == --release ]]; then
  (arch="$machine"; compile Sources/Core/*.swift Tests/Checks.swift -o "$stage/checks")
  if [[ "$mode" == --release ]]; then
    /usr/bin/python3 -BS -m unittest discover -s Tests -p 'test*.py'
  fi
  if /usr/bin/python3 -BS -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
    temp=$(mktemp -d)
    trap 'rm -f "$temp/collectors.json"; rmdir "$temp"' EXIT
    /usr/bin/python3 -BS -m collectors --demo --output "$temp/collectors.json"
    "$stage/checks" "$temp/collectors.json"
  else
    echo "Skipping collector integration test (requires Python 3.9+)."
    "$stage/checks"
  fi
fi
mkdir -p "$app/Contents/MacOS" "$panel/Contents/MacOS" "$panel/Contents/Resources" \
  "$app/Contents/Resources"
(arch="$machine"; compile script/AppIcon.swift -o "$stage/artwork")
"$stage/artwork" "$app/Contents/Resources/AppIcon.icns"
cp "$app/Contents/Resources/AppIcon.icns" "$panel/Contents/Resources/"
plist "$panel" MonitorPanel io.github.vasche76.network-monitor.panel 'Monitor Panel'
plist "$app" NetworkMonitor io.github.vasche76.network-monitor 'Vasche Network Monitor'
cp Examples/demo.json "$panel/Contents/Resources/"
build_binary "$panel/Contents/MacOS/MonitorPanel" Sources/Core/*.swift Sources/App/*.swift
sign "$panel"
slices=("$arch")
if [[ "$arch" == universal ]]; then slices=(x86_64 arm64); fi
{
  printf 'enum PanelBuild { static let hashes = [\n'
  for slice in "${slices[@]}"; do
    hash=$(codesign -d --arch "$slice" --verbose=4 "$panel" 2>&1 | sed -n 's/^CDHash=//p')
    [[ "$hash" =~ ^[0-9a-f]{40}$ ]]
    printf '  "%s",\n' "$hash"
  done
  printf '] }\n'
} >"$stage/PanelBuild.swift"
build_binary "$app/Contents/MacOS/NetworkMonitor" Sources/Core/*.swift Sources/Launcher/*.swift "$stage/PanelBuild.swift"
sign "$app"
if [[ "$mode" == --verify || "$mode" == --release ]]; then
  "$app/Contents/MacOS/NetworkMonitor" --check-signature
fi
mkdir -p "$PWD/.build/$arch"
if [[ -e "$target" || -L "$target" ]]; then
  mv "$target" "$stage/previous"
fi
mv "$app" "$target"
echo "Built $target"
if [[ "$mode" == --release ]]; then
  /usr/bin/python3 -IBS script/package.py "$target" "$PWD/.build/release"
fi
if [[ "$mode" == run ]]; then open "$target"; fi
