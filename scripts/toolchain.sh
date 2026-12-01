#!/bin/bash
# Sourced by the build scripts; only changes the current process environment.
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -z "${DEVELOPER_DIR:-}" ]; then
    SELECTED_DEVELOPER_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [ -d "$SELECTED_DEVELOPER_DIR/Platforms/MacOSX.platform" ]; then
        export DEVELOPER_DIR="$SELECTED_DEVELOPER_DIR"
    elif [ -d /Applications/Xcode.app/Contents/Developer ]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    else
        echo '未找到完整 Xcode。请安装并完成首次启动，或指定 DEVELOPER_DIR。' >&2
        exit 1
    fi
fi
BUILD_ROOT="${MENUTODO_BUILD_DIR:-$PROJECT_ROOT/.build}"
