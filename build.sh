#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name="The Explorer"
app="$PWD/$name.app/Contents"
mkdir -p .build/{tmp,cache,home}
export TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/cache" SWIFT_MODULECACHE_PATH="$PWD/.build/cache"
export HOME="$PWD/.build/home" CFFIXED_USER_HOME="$PWD/.build/home"
dev="$(xcode-select -p)"
export SDKROOT="$dev/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
export PATH="$PWD/.build/swift-6.4.4.xctoolchain/usr/bin:$dev/Toolchains/XcodeDefault.xctoolchain/usr/bin:$PATH"
args=(-swift-version 6 -sdk "$SDKROOT" -target "$(uname -m)-apple-macosx14.0" -parse-as-library)
case "${1:-build}" in
  test)
    swiftc "${args[@]}" Sources/Storage.swift Sources/FolderSize.swift Sources/Operations.swift Tests/Tests.swift -o .build/tests
    .build/tests
    swiftc "${args[@]}" Sources/{Storage,FolderSize,Operations,Explorer}.swift Tests/Navigation.swift -o .build/navigation
    .build/navigation
    exit ;;
  check)
    swiftc "${args[@]}" -typecheck Sources/*.swift
    exit ;;
  version) swiftc --version; exit ;;
  release) args+=(-O) ;;
  build) ;;
  *) echo "Usage: ./build.sh [build|release|check|version|test]"; exit 1 ;;
esac
swiftc "${args[@]}" Sources/*.swift -module-name TheExplorer -o .build/Explorer
mkdir -p "$app/MacOS" "$app/Resources"
cp .build/Explorer .build/Explorer.new
mv -f .build/Explorer.new "$app/MacOS/Explorer"
cp Resources/AppIcon.icns "$app/Resources/"
sed "s/@NAME@/$name/g" Resources/Info.plist > "$app/Info.plist"
codesign --force -s - "$PWD/$name.app"
echo "$PWD/$name.app"
