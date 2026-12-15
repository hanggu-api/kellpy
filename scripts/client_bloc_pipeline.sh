#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$PROJECT_ROOT/app_flutter"

cd "$APP_DIR"

echo "[1/6] Resolving Flutter dependencies"
flutter pub get

echo "[2/6] Checking Dart formatting"
dart format --output=show --set-exit-if-changed \
  lib/blocs \
  lib/main.dart \
  lib/screens/client/client_explore_screen.dart \
  lib/screens/client/pharmacy_screen.dart \
  lib/widgets/storefront_pages.dart \
  test/client_store_discovery_test.dart \
  test/client_food_ordering_screen_test.dart \
  test/pharmacy_bloc_test.dart \
  test/store_cart_bloc_test.dart >/dev/null

echo "[3/6] Running static analysis"
flutter analyze --no-fatal-infos

echo "[4/6] Running BLoC and critical client tests"
flutter test \
  test/client_store_discovery_test.dart \
  test/client_food_ordering_screen_test.dart \
  test/pharmacy_bloc_test.dart \
  test/store_cart_bloc_test.dart

echo "[5/6] Running complete Flutter test suite"
flutter test

echo "[6/6] Building release APK"
flutter build apk --release

echo "Client BLoC pipeline completed successfully."
