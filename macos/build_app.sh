#!/usr/bin/env bash
# Builds standalone native macOS application dist/AnimeDlp.app (SwiftUI + Liquid Glass + AVKit + PythonKit).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

APP_NAME="AnimeDlp"
APP_BUNDLE="$REPO_ROOT/dist/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"

VERSION="$(grep -m1 '^version = ' pyproject.toml | sed -E 's/version = "(.*)"/\1/')"
if [ -z "$VERSION" ]; then
  VERSION="0.0.0"
fi

echo "=== Building Swift Release binary (AnimeDlp v${VERSION}) ==="
swift build --package-path "$REPO_ROOT/macos" -c release

SWIFT_BIN="$REPO_ROOT/macos/.build/release/AnimeDlpMac"
if [ ! -x "$SWIFT_BIN" ]; then
  echo "ERROR: Compiled binary not found at $SWIFT_BIN" >&2
  exit 1
fi

if [ ! -f "$REPO_ROOT/packaging/macos/AnimeDlp.icns" ]; then
  echo "=== Generating AnimeDlp.icns ==="
  chmod +x "$REPO_ROOT/packaging/macos/make_icns.sh"
  "$REPO_ROOT/packaging/macos/make_icns.sh"
fi

echo "=== Assembling ${APP_BUNDLE} ==="
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources" "$CONTENTS_DIR/Frameworks"

cp "$SWIFT_BIN" "$CONTENTS_DIR/MacOS/${APP_NAME}"
chmod 755 "$CONTENTS_DIR/MacOS/${APP_NAME}"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$CONTENTS_DIR/MacOS/${APP_NAME}" 2>/dev/null || true

cp "$REPO_ROOT/packaging/macos/AnimeDlp.icns" "$CONTENTS_DIR/Resources/AnimeDlp.icns"
cp "$REPO_ROOT/macos/Sources/AnimeDlpMac/Resources/macos_bridge.py" "$CONTENTS_DIR/Resources/macos_bridge.py"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleDisplayName</key>
    <string>Anime Downloader</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AnimeDlp</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.alttux.AnimeDlp</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Anime Downloader</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

VENV_PATH="$REPO_ROOT/.venv"
if [ ! -d "$VENV_PATH" ]; then
  echo "ERROR: .venv not found at $VENV_PATH" >&2
  exit 1
fi

"$VENV_PATH/bin/python" "$REPO_ROOT/macos/bundle_python.py" \
  --app "$APP_BUNDLE" \
  --repo-root "$REPO_ROOT" \
  --venv "$VENV_PATH" \
  --version "$VERSION"

echo "=== Signing ${APP_BUNDLE} ==="
codesign --force --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "=== Running standalone .app self-test ==="
"$CONTENTS_DIR/MacOS/${APP_NAME}" --self-test

echo "=== Build complete: $APP_BUNDLE ($(du -sh "$APP_BUNDLE" | cut -f1)) ==="
