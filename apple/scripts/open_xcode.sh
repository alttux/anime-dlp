#!/usr/bin/env bash
# One-command developer setup: prepares Python.xcframework + pure-Python site-packages,
# generates apple/AnimeDlp.xcodeproj via XcodeGen, and opens it in Xcode.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APPLE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "error: xcodegen is required. Install with: brew install xcodegen"
    exit 1
fi

"$SCRIPT_DIR/prepare_python_runtime.sh"
(cd "$APPLE_DIR" && xcodegen generate)
open "$APPLE_DIR/AnimeDlp.xcodeproj"
