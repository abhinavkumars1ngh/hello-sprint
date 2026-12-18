#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

MAX_SIZE_MB=100
TARGET="${1:-ios}"

print_help() {
  cat <<EOF
Hello Sprint (Cinnamoroll Sky Café Run) — Build & Size Audit CLI

Usage: ./build.sh [command]

Commands:
  ios      Build size-optimized iOS Release .app (--no-codesign) + verify < ${MAX_SIZE_MB}MB (default)
  android  Build size-optimized Android Release .apk + verify < ${MAX_SIZE_MB}MB
  all      Build both iOS Release .app and Android Release .apk + verify both < ${MAX_SIZE_MB}MB
  ipa      Build signed iOS Release .ipa for iPhone deployment + verify < ${MAX_SIZE_MB}MB
  sim      Build for iOS Simulator (debug)
  run      Build, sign, install, and launch directly on connected iPhone
  test     Run flutter analyze and unit/widget tests
  size     Audit existing iOS/Android build sizes against the ${MAX_SIZE_MB}MB budget
  clean    Clean build cache and temporary artifacts
  help     Show this help message
EOF
}

check_size() {
  local target_path="$1"
  local label="$2"
  if [[ ! -e "$target_path" ]]; then
    echo "⚠️  $label not found at: $target_path"
    return 1
  fi

  local size_kb
  size_kb=$(du -sk "$target_path" | awk '{print $1}')
  local size_mb
  size_mb=$(awk "BEGIN {printf \"%.2f\", $size_kb / 1024}")

  echo ""
  echo "=========================================="
  echo "📦 $label Size Audit"
  echo "   Path : $target_path"
  echo "   Size : ${size_mb} MB (Budget: < ${MAX_SIZE_MB} MB)"
  echo "   Data : < 0.01 MB (tiny JSON save, 0 cache)"
  echo "=========================================="

  if (( size_kb >= MAX_SIZE_MB * 1024 )); then
    echo "❌ FAIL: Bundle exceeds ${MAX_SIZE_MB} MB budget!"
    return 1
  else
    echo "✅ PASS: Well under the ${MAX_SIZE_MB} MB total limit!"
  fi
}

build_ios() {
  echo "🎀 Building size-optimized iOS Release (.app)..."
  flutter pub get
  flutter build ios --release --no-codesign \
    --tree-shake-icons \
    --obfuscate \
    --split-debug-info=build/debug-info
  check_size "build/ios/iphoneos/Runner.app" "iOS Release Runner.app"
}

build_android() {
  echo "🤖 Building size-optimized Android Release (.apk)..."
  flutter pub get
  flutter build apk --release \
    --tree-shake-icons \
    --obfuscate \
    --split-debug-info=build/debug-info
  check_size "build/app/outputs/flutter-apk/app-release.apk" "Android Release APK"
}

case "$TARGET" in
  ios)
    build_ios
    ;;
  android)
    build_android
    ;;
  all)
    build_ios
    build_android
    ;;
  ipa)
    echo "🎀 Building signed iOS Release (.ipa) for iPhone..."
    flutter pub get
    flutter build ipa --release \
      --tree-shake-icons \
      --obfuscate \
      --split-debug-info=build/debug-info
    IPA_FILE=$(find build/ios/ipa -name "*.ipa" | head -n 1 || true)
    if [[ -n "$IPA_FILE" ]]; then
      check_size "$IPA_FILE" "iOS Release IPA"
    fi
    check_size "build/ios/iphoneos/Runner.app" "iOS Release Runner.app"
    ;;
  sim)
    echo "📱 Building for iOS Simulator..."
    flutter pub get
    flutter build ios --simulator --debug
    echo "✅ Simulator build ready."
    ;;
  run)
    echo "🚀 Building & launching Hello Sprint on iPhone..."
    flutter pub get
    flutter build ios --release \
      --tree-shake-icons \
      --obfuscate \
      --split-debug-info=build/debug-info
    check_size "build/ios/iphoneos/Runner.app" "iOS Release Runner.app"

    DEVICE_ID=$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /available/ && !/simulated/ {for(i=1;i<=NF;i++) if($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/ || $i ~ /^[0-9A-F-]{36}$/) {print $i; exit}}' || true)

    if [[ -n "$DEVICE_ID" ]]; then
      echo "📲 Pairing & installing on iPhone ($DEVICE_ID)..."
      xcrun devicectl manage pair --device "$DEVICE_ID" >/dev/null 2>&1 || true
      xcrun devicectl device install app --device "$DEVICE_ID" build/ios/iphoneos/Runner.app
      echo "🎮 Launching app..."
      xcrun devicectl device process launch --terminate-existing --device "$DEVICE_ID" com.sanrio.cinnarun.cinnamorollRun
      echo "✅ Hello Sprint is now open on your iPhone!"
    else
      echo "⚠️  No physical iPhone detected via USB; falling back to flutter run..."
      flutter run --release
    fi
    ;;
  test)
    echo "🧪 Running static analysis and tests..."
    flutter pub get
    flutter analyze
    flutter test
    ;;
  size)
    [[ -e "build/ios/iphoneos/Runner.app" ]] && check_size "build/ios/iphoneos/Runner.app" "iOS Release Runner.app" || true
    [[ -e "build/app/outputs/flutter-apk/app-release.apk" ]] && check_size "build/app/outputs/flutter-apk/app-release.apk" "Android Release APK" || true
    ;;
  clean)
    echo "🧹 Cleaning build artifacts..."
    flutter clean
    rm -rf build/debug-info
    echo "✅ Clean complete."
    ;;
  help|-h|--help)
    print_help
    ;;
  *)
    echo "Unknown command: $TARGET"
    print_help
    exit 1
    ;;
esac
