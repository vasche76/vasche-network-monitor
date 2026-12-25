#!/bin/bash
# Build from a clean checkout. Never install a login item or stop an existing app.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
  run|--verify|--build-only|--preview) ;;
  *) echo "Usage: $0 [--build-only|--verify|--preview]" >&2; exit 64 ;;
esac
machine=$(uname -m)
arch="${ARCH:-$machine}"
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported CPU" >&2; exit 64 ;; esac
if [[ "$arch" != "$machine" && "$mode" != --build-only ]]; then
  echo 'Use --build-only for another CPU.' >&2; exit 64
fi
umask 077
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/build.XXXXXXXX")
app="$stage/Vasche Network Monitor.app"
panel="$app/Contents/Helpers/MonitorPanel.app"
target="$PWD/.build/$arch/Vasche Network Monitor.app"
compile() {
  xcrun swiftc -swift-version 5 -parse-as-library -target "$arch-apple-macosx15.0" \
    -whole-module-optimization -O -module-cache-path "$PWD/.build/cache" "$@"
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
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleShortVersionString</key><string>0.2.0</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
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
  codesign --verify --strict --deep "$1"
}
if [[ "$mode" == --preview ]]; then
  compile Sources/Core/*.swift Sources/App/Card.swift Tests/Preview.swift -o "$stage/preview"
  mkdir -p docs
  TZ=UTC "$stage/preview" -AppleLanguages '(en)'
  exit 0
fi
if [[ "$mode" == --verify ]]; then
  compile Sources/Core/*.swift Tests/Checks.swift -o "$stage/checks"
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
mkdir -p "$app/Contents/MacOS" "$panel/Contents/MacOS" "$panel/Contents/Resources"
plist "$panel" MonitorPanel io.github.vasche76.network-monitor.panel 'Monitor Panel'
plist "$app" NetworkMonitor io.github.vasche76.network-monitor 'Vasche Network Monitor'
cp Examples/demo.json "$panel/Contents/Resources/"
compile Sources/Core/*.swift Sources/App/*.swift -o "$panel/Contents/MacOS/MonitorPanel"
sign "$panel"
hash=$(codesign -dv --verbose=4 "$panel" 2>&1 | sed -n 's/^CDHash=//p')
[[ "$hash" =~ ^[0-9a-f]{40}$ ]]
printf 'enum PanelBuild { static let hash = "%s" }\n' "$hash" >"$stage/PanelBuild.swift"
compile Sources/Core/*.swift Sources/Launcher/*.swift "$stage/PanelBuild.swift" -o "$app/Contents/MacOS/NetworkMonitor"
sign "$app"
if [[ "$mode" == --verify ]]; then
  "$app/Contents/MacOS/NetworkMonitor" --check-signature
fi
mkdir -p "$PWD/.build/$arch"
if [[ -e "$target" || -L "$target" ]]; then
  mv "$target" "$stage/previous"
fi
mv "$app" "$target"
echo "Built $target"
if [[ "$mode" == run ]]; then open "$target"; fi
