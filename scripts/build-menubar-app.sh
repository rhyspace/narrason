#!/bin/zsh
set -euo pipefail

repo_root="${0:A:h:h}"
package_root="$repo_root/clients/macos/NarrasonMenuBar"
destination_app="$repo_root/dist/Narrason.app"
staging_root="$(mktemp -d /private/tmp/narrason-app-build.XXXXXX)"
trap 'rm -rf "$staging_root"' EXIT
app_root="$staging_root/Narrason.app"
build_root="${NARRASON_SWIFT_BUILD_DIR:-$package_root/.build}"
module_cache_root="$build_root/module-cache"
swift_sdk="$(xcrun --sdk macosx --show-sdk-path)"

# Some Command Line Tools releases briefly ship a compiler that is newer than
# the default SDK. The bundled macOS 15.4 SDK remains compatible with our
# macOS 14 deployment target and keeps command-line-only machines buildable.
if ! xcodebuild -version >/dev/null 2>&1 && [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk ]]; then
  swift_sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk
fi

cd "$repo_root"
node scripts/prepare-macos-server.mjs
cd "$package_root"
mkdir -p "$module_cache_root"
export SDKROOT="$swift_sdk"
export SWIFTPM_MODULECACHE_OVERRIDE="$module_cache_root"
export CLANG_MODULE_CACHE_PATH="$module_cache_root"
swift build --disable-sandbox --scratch-path "$build_root" -c release --sdk "$swift_sdk"
binary_path="$(swift build --disable-sandbox --scratch-path "$build_root" -c release --sdk "$swift_sdk" --show-bin-path)/NarrasonMenuBar"

rm -rf "$app_root"
mkdir -p "$app_root/Contents/MacOS" "$app_root/Contents/Resources"
cp "$binary_path" "$app_root/Contents/MacOS/NarrasonMenuBar"
cp "$package_root/Info.plist" "$app_root/Contents/Info.plist"
cp "$package_root/Resources/Narrason.icns" "$app_root/Contents/Resources/Narrason.icns"
cp "$repo_root/public/assets/narrason-mark.png" "$app_root/Contents/Resources/narrason-mark.png"
cp "$package_root/Resources/NarrasonMenuBarTemplate.png" "$app_root/Contents/Resources/NarrasonMenuBarTemplate.png"

cp "$repo_root/clients/ios/Narrason/Resources/Lucide/"{lucide.ttf,codepoints.json} "$app_root/Contents/Resources/"

# The installer media is a sibling of the App, never a developer checkout path.
plutil -replace NarrasonServerPayloadName -string "NarrasonServer" "$app_root/Contents/Info.plist"
# iCloud-backed checkouts can carry Finder/resource-fork metadata into the
# bundle. Strip it before codesign so the packaged app remains signable.
if command -v xattr >/dev/null 2>&1; then
  xattr -cr "$app_root"
fi
codesign_identity="${NARRASON_CODESIGN_IDENTITY:-}"
if [[ -n "$codesign_identity" ]]; then
  # The free folder-picker workflow must not register an app-owned iCloud container.
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :NarrasonUseAppICloudContainer' "$app_root/Contents/Info.plist" 2>/dev/null || true)" == "true" ]]; then
    codesign --force --deep --sign "$codesign_identity" --entitlements "$package_root/NarrasonMenuBar.entitlements" "$app_root"
  else
    codesign --force --deep --sign "$codesign_identity" "$app_root"
  fi
else
  # Local builds cannot use restricted iCloud entitlements with ad-hoc signing.
  codesign --force --deep --sign - "$app_root"
fi
codesign --verify --deep --strict "$app_root"
rm -rf "$destination_app"
ditto --norsrc --noextattr "$app_root" "$destination_app"
xattr -cr "$destination_app"
codesign --verify --deep --strict "$destination_app"
echo "$destination_app"
