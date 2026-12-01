#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"
CONFIGURATION="${1:-Debug}"
case "$CONFIGURATION" in Debug|Release) ;; *) echo '用法：build.sh [Debug|Release]' >&2; exit 1 ;; esac
xcodebuild -project "$PROJECT_ROOT/MenuTodo.xcodeproj" -scheme MenuTodo \
    -configuration "$CONFIGURATION" -derivedDataPath "$BUILD_ROOT" \
    -disableAutomaticPackageResolution build
printf '\n应用位置：%s/Build/Products/%s/MenuTodo.app\n' "$BUILD_ROOT" "$CONFIGURATION"
