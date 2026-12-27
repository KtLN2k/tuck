#!/bin/bash
# Builds bin/Tuck.app: a menu bar app (no Dock icon) holding a universal tuck binary
# (Apple silicon + Intel). The app draws its own icon during the build.
# Needs the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p bin build

MIN_OS=13.0
APP=bin/Tuck.app
VERSION=$(cat VERSION 2>/dev/null || echo 0.1.0)
SRC=(Sources/*.swift)

compile() {  # $1 = arch, $2 = optional SDK path
  local sdk_args=()
  [ -n "${2:-}" ] && sdk_args=(-sdk "$2")
  swiftc -O ${sdk_args[@]+"${sdk_args[@]}"} -module-name Tuck -target "$1-apple-macos$MIN_OS" \
    "${SRC[@]}" -o "build/tuck-$1" 2>build/swiftc.log
}

# The newest SDK sometimes does not match the installed compiler, so fall back
# to older SDKs until one works.
SDKS=("")
for s in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX*.*.sdk 2>/dev/null | sort -rV); do SDKS+=("$s"); done

for sdk in "${SDKS[@]}"; do
  if compile arm64 "$sdk" && compile x86_64 "$sdk"; then
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    lipo -create build/tuck-arm64 build/tuck-x86_64 -output "$APP/Contents/MacOS/tuck"
    ICON=""
    if "$APP/Contents/MacOS/tuck" icon --out build/Tuck.iconset >/dev/null 2>&1 &&
       iconutil -c icns build/Tuck.iconset -o "$APP/Contents/Resources/Tuck.icns" 2>/dev/null; then
      ICON="<key>CFBundleIconFile</key><string>Tuck</string>"
    else
      echo "note: built without an icon" >&2
    fi
    cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.tuck</string>
  <key>CFBundleName</key><string>Tuck</string>
  <key>CFBundleDisplayName</key><string>Tuck</string>
  <key>CFBundleExecutable</key><string>tuck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  $ICON
</dict>
</plist>
PLIST
    codesign --force --sign - "$APP" >/dev/null 2>&1 || true
    rm -rf build
    echo "built $APP${sdk:+ (SDK: $(basename "$sdk"))}"
    exit 0
  fi
done

echo "build failed:" >&2
cat build/swiftc.log >&2
exit 1
