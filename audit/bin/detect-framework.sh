#!/usr/bin/env bash
#
# Framework detection. Prints:
#   FRAMEWORK=<laravel|nextjs|nuxt|django|react-native|flutter|ios|android|generic>
#   PLATFORM=<web|native|cross>
#
# Usage: bash detect-framework.sh [PROJECT_ROOT]
# Used by /screens.
set -euo pipefail

ROOT="${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$ROOT"

PLATFORM="web"

if [ -f "artisan" ]; then
  FRAMEWORK="laravel"
elif [ -f "package.json" ] && grep -q '"react-native"' package.json 2>/dev/null; then
  FRAMEWORK="react-native"
  PLATFORM="cross"
elif [ -f "pubspec.yaml" ] && grep -q '^flutter:' pubspec.yaml 2>/dev/null; then
  FRAMEWORK="flutter"
  PLATFORM="cross"
elif [ -f "package.json" ] && grep -q '"next"' package.json 2>/dev/null; then
  FRAMEWORK="nextjs"
elif [ -f "nuxt.config.ts" ] || [ -f "nuxt.config.js" ]; then
  FRAMEWORK="nuxt"
elif [ -f "manage.py" ]; then
  FRAMEWORK="django"
elif ls -d ./*.xcodeproj >/dev/null 2>&1 || ls -d ./*.xcworkspace >/dev/null 2>&1 || { [ -f "Package.swift" ] && find . -maxdepth 3 -name "*.swift" -path "*Sources*" | head -1 | grep -q .; }; then
  FRAMEWORK="ios"
  PLATFORM="native"
elif [ -f "settings.gradle" ] || [ -f "settings.gradle.kts" ]; then
  FRAMEWORK="android"
  PLATFORM="native"
else
  FRAMEWORK="generic"
fi

echo "FRAMEWORK=$FRAMEWORK"
echo "PLATFORM=$PLATFORM"
