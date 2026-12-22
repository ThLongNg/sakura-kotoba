#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAC_DIR="$ROOT/macos-app"
APP_BUNDLE="$ROOT/Sakura Kotoba.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "1. Generating Sakura Liquid Glass App Icon..."
swiftc -O -framework Cocoa "$MAC_DIR/generate_icon.swift" -o "$MAC_DIR/generate_icon"
"$MAC_DIR/generate_icon" "$MAC_DIR/icon_1024.png"

ICONSET="$MAC_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
sips -z 128 128   "$MAC_DIR/icon_1024.png" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256   "$MAC_DIR/icon_1024.png" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512   "$MAC_DIR/icon_1024.png" --out "$ICONSET/icon_512x512.png" >/dev/null
cp "$MAC_DIR/icon_1024.png" "$ICONSET/icon_512x512@2x.png"

python3 - "$ICONSET" "$RES_DIR/AppIcon.icns" << 'PY'
import os, struct, sys
iconset, out_icns = sys.argv[1], sys.argv[2]
mapping = [
    (b"ic07", "icon_128x128.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for code, fname in mapping:
    with open(os.path.join(iconset, fname), "rb") as f:
        data = f.read()
    chunks += struct.pack(">4sI", code, 8 + len(data)) + data
with open(out_icns, "wb") as f:
    f.write(struct.pack(">4sI", b"icns", 8 + len(chunks)) + chunks)
PY

echo "2. Compiling native macOS Swift executable..."
swiftc -O -framework Cocoa -framework WebKit "$MAC_DIR/SakuraKotobaApp.swift" -o "$MACOS_DIR/SakuraKotoba"

echo "3. Bundling server, web UI, and Info.plist..."
cp "$ROOT/server.py" "$RES_DIR/server.py"
cp -R "$ROOT/web" "$RES_DIR/web"

cat << 'PLIST' > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>Sakura Kotoba</string>
  <key>CFBundleDisplayName</key>
  <string>Sakura Kotoba</string>
  <key>CFBundleIdentifier</key>
  <string>com.local.sakura-kotoba</string>
  <key>CFBundleVersion</key>
  <string>1.0.0</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleExecutable</key>
  <string>SakuraKotoba</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
  </dict>
</dict>
</plist>
PLIST

echo "✅ Built native macOS app: $APP_BUNDLE"
