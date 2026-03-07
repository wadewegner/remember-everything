#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$SCRIPT_DIR"
MACOS_DIR="$ROOT_DIR/macos"

# --- Stop running instances ---
echo "[build_macos] Stopping any running instances of the app..."
killall RememberEverything 2>/dev/null || true

# --- Clean up old /Applications copy if it exists ---
if [ -d "/Applications/RememberEverything.app" ]; then
    echo "[build_macos] Removing old /Applications/RememberEverything.app..."
    sudo rm -rf "/Applications/RememberEverything.app"
fi

# --- Automatic Permission Reset ---

# Extract Bundle ID from project.yml
BUNDLE_ID=$(grep "PRODUCT_BUNDLE_IDENTIFIER:" "$MACOS_DIR/project.yml" | sed 's/.*: //')

if [ -z "$BUNDLE_ID" ]; then
    echo "Error: Could not extract PRODUCT_BUNDLE_IDENTIFIER from project.yml" >&2
    exit 1
fi

echo "[build_macos] Resetting Screen Recording permission for bundle ID: $BUNDLE_ID"
echo "You may be prompted for your administrator password to continue."
sudo tccutil reset ScreenCapture "$BUNDLE_ID"
# --- End Reset ---

MODE="debug"
if [[ ${1-} == "--release" ]]; then
  MODE="release"
fi

    BUILD_CONFIGURATION="Debug"
    DERIVED_DATA_SUFFIX="macos"
    INSTALL_TO_APPLICATIONS=false

    for arg in "$@"; do
      case $arg in
        --release)
          BUILD_CONFIGURATION="Release"
          DERIVED_DATA_SUFFIX="macos-release"
          INSTALL_TO_APPLICATIONS=true
          shift
          ;;
        --reset-permissions)
          # This flag is handled by the reset block above, just consume it
          shift
          ;;
        *)
          # Unknown option, ignore for now or handle error
          shift
          ;;
      esac
    done

    DERIVED_DATA="$ROOT_DIR/.derived/$DERIVED_DATA_SUFFIX"
    APP_NAME="RememberEverything.app"
    BUILT_APP_PATH="$DERIVED_DATA/Build/Products/$BUILD_CONFIGURATION/$APP_NAME"
    INSTALL_PATH="/Applications/$APP_NAME"

echo "[build_macos] Checking Xcode selection..."
if ! xcode-select -p | grep -q "Xcode.app/Contents/Developer"; then
  echo "Error: Full Xcode is not selected." >&2
  echo "Run: sudo xcode-select -s \"/Applications/Xcode.app/Contents/Developer\"" >&2
  exit 1
fi

echo "[build_macos] Checking for XcodeGen..."
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "Error: xcodegen is not installed. Install via: brew install xcodegen" >&2
  exit 1
fi

echo "[build_macos] Cleaning previous build artifacts..."
rm -rf "$MACOS_DIR/build" "$DERIVED_DATA"

echo "[build_macos] Generating Xcode project via XcodeGen..."
pushd "$MACOS_DIR" >/dev/null
xcodegen generate

    xcodebuild -project RememberEverything.xcodeproj -scheme RememberEverything -configuration "$BUILD_CONFIGURATION" -derivedDataPath "$DERIVED_DATA"

    if [ "$INSTALL_TO_APPLICATIONS" = true ]; then
      echo "[build_macos] Installing $BUILD_CONFIGURATION to /Applications..."
      sudo rm -rf "$INSTALL_PATH" || true # Remove existing app if any
      sudo cp -R -f "$BUILT_APP_PATH" "/Applications/"
      APP_PATH="$INSTALL_PATH"
    else
      APP_PATH="$BUILT_APP_PATH"
    fi

    echo "[build_macos] Opening app..."
    if [ -d "$APP_PATH" ]; then
      open "$APP_PATH"
      echo "[build_macos] Launched: $APP_PATH"
    else
      echo "Error: Build finished, but app not found at: $APP_PATH" >&2
  exit 1
fi
popd >/dev/null
