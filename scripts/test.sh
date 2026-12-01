#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"
xcodebuild -project "$PROJECT_ROOT/MenuTodo.xcodeproj" -scheme MenuTodo \
    -configuration Debug -derivedDataPath "$BUILD_ROOT" \
    -destination "platform=macOS,arch=$(uname -m)" \
    -disableAutomaticPackageResolution build-for-testing
# These are unhosted logic tests: execute the bundle directly, without testmanagerd.
xcrun xctest "$BUILD_ROOT/Build/Products/Debug/MenuTodoTests.xctest"
