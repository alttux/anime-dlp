#!/usr/bin/env bash
# Xcode Build Phase script: embeds BeeWare Python 3.14 stdlib + pure-Python site-packages
# into the built .app bundle for both iOS/iPadOS and macOS.
set -euo pipefail

SITE_SRC="$PROJECT_DIR/BuildResources/site-packages"
if [ ! -d "$SITE_SRC" ]; then
    echo "error: Missing $SITE_SRC. Run ./apple/scripts/prepare_python_runtime.sh first."
    exit 1
fi

if [ "${EFFECTIVE_PLATFORM_NAME:-}" = "-iphoneos" ] || [ "${EFFECTIVE_PLATFORM_NAME:-}" = "-iphonesimulator" ]; then
    echo "==> Embedding Python 3.14 stdlib + site-packages for iOS ($EFFECTIVE_PLATFORM_NAME, archs=$ARCHS)..."
    # BeeWare utils.sh expects site-packages to already be inside $CODESIGNING_FOLDER_PATH before install_site_packages
    rm -rf "$CODESIGNING_FOLDER_PATH/site-packages"
    rsync -a --delete "$SITE_SRC/" "$CODESIGNING_FOLDER_PATH/site-packages/"

    # Ensure EXPANDED_CODE_SIGN_IDENTITY has a safe fallback for simulator / ad-hoc builds
    export EXPANDED_CODE_SIGN_IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"
    export EXPANDED_CODE_SIGN_IDENTITY_NAME="${EXPANDED_CODE_SIGN_IDENTITY_NAME:-ad-hoc}"

    source "$PROJECT_DIR/Vendor/Python-iOS/Python.xcframework/build/utils.sh"
    install_python "Vendor/Python-iOS/Python.xcframework"
    install_site_packages "Vendor/Python-iOS/Python.xcframework" "site-packages"

    # Remove stdlib test suites & tkinter to keep .ipa lean and fast to install on iPad
    rm -rf "$CODESIGNING_FOLDER_PATH/python/lib/python3.14/test" \
           "$CODESIGNING_FOLDER_PATH/python/lib/python3.14/tkinter" \
           "$CODESIGNING_FOLDER_PATH/python/lib/python3.14/idlelib" \
           "$CODESIGNING_FOLDER_PATH/python/lib/python3.14/turtledemo" \
           "$CODESIGNING_FOLDER_PATH/python/lib/python3.14/ensurepip" \
           2>/dev/null || true
else
    echo "==> Embedding pure-Python site-packages for macOS..."
    RES_DIR="$CODESIGNING_FOLDER_PATH/Contents/Resources"
    mkdir -p "$RES_DIR/site-packages"
    rsync -a --delete "$SITE_SRC/" "$RES_DIR/site-packages/"
fi
