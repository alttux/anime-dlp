#!/usr/bin/env bash
# Builds a standalone Release unsigned iOS/iPadOS .ipa (for AltStore, SideStore,
# Sideloadly, TrollStore, or re-signing) into dist/AnimeDlp.ipa.
# Does NOT touch pyproject.toml version (version is managed only by CI).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APPLE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT_DIR="$(cd "$APPLE_DIR/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
DERIVED_DATA="$APPLE_DIR/build/DerivedData-IPA"
STAGING_DIR="$APPLE_DIR/build/ipa-staging"

if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "error: xcodegen is required (brew install xcodegen)"
    exit 1
fi

VERSION="$(python3 -c "
import pathlib, re
text = pathlib.Path('$ROOT_DIR/pyproject.toml').read_text(encoding='utf-8')
m = re.search(r'^version\s*=\s*\"([^\"]+)\"', text, re.M)
assert m, 'version not found in pyproject.toml'
print(m.group(1))
")"
echo "==> Building AnimeDlp iOS/iPadOS Release .ipa (v${VERSION})..."

# 1. Ensure embedded Python 3.14 XCFramework + pure-Python site-packages are fresh
"$SCRIPT_DIR/prepare_python_runtime.sh"

# 2. Generate Xcode project from apple/project.yml
(cd "$APPLE_DIR" && xcodegen generate)

# 3. Clean build Release for generic iOS device (arm64, unsigned)
rm -rf "$DERIVED_DATA" "$STAGING_DIR"
xcodebuild \
    -project "$APPLE_DIR/AnimeDlp.xcodeproj" \
    -scheme AnimeDlp \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED_DATA" \
    MARKETING_VERSION="$VERSION" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    AD_HOC_CODE_SIGNING_ALLOWED=YES \
    build

APP_PATH="$DERIVED_DATA/Build/Products/Release-iphoneos/AnimeDlp.app"
if [ ! -d "$APP_PATH" ]; then
    echo "error: Built app not found at $APP_PATH"
    exit 1
fi

# Strip any stale mobileprovision if present
rm -f "$APP_PATH/embedded.mobileprovision"

# Verify critical bundle components exist
for required in \
    "AnimeDlp" \
    "Info.plist" \
    "Frameworks/Python.framework/Python" \
    "python/lib/python3.14/site-packages/anime_dlp/__init__.py" \
    "python/lib/python3.14/site-packages/certifi/cacert.pem"
do
    if [ ! -e "$APP_PATH/$required" ]; then
        echo "error: Missing expected bundle file: $required"
        exit 1
    fi
done

# Verify zero unconverted .so files remain inside the iOS app bundle
LEFTOVER_SO="$(find "$APP_PATH" -name "*.so" || true)"
if [ -n "$LEFTOVER_SO" ]; then
    echo "error: Found unconverted .so files in iOS bundle:"
    echo "$LEFTOVER_SO"
    exit 1
fi

# 4. Package Payload/AnimeDlp.app into dist/AnimeDlp.ipa
mkdir -p "$STAGING_DIR/Payload" "$DIST_DIR"
ditto "$APP_PATH" "$STAGING_DIR/Payload/AnimeDlp.app"

OUT_IPA="$DIST_DIR/AnimeDlp.ipa"
rm -f "$OUT_IPA"
(cd "$STAGING_DIR" && zip -qry -9 "$OUT_IPA" Payload)

rm -rf "$STAGING_DIR"

echo "==> Created: $OUT_IPA ($(du -sh "$OUT_IPA" | awk '{print $1}'))"
echo "==> Ready for installation via AltStore / SideStore / Sideloadly / TrollStore."
