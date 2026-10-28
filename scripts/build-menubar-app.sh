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

# The host still runs on macOS 14+, but controls require an Xcode 26+ SDK.
cd "$repo_root"
node scripts/prepare-macos-server.mjs
cd "$package_root"
mkdir -p "$module_cache_root"
export SDKROOT="$swift_sdk"
export SWIFTPM_MODULECACHE_OVERRIDE="$module_cache_root"
export CLANG_MODULE_CACHE_PATH="$module_cache_root"
# Control Center discovers embedded WidgetKit extensions and App Intents metadata.
# SwiftPM alone only produces the host executable, so use the Xcode app target.
command -v xcodegen >/dev/null || { print -u2 "Building Narrason controls requires XcodeGen."; exit 1; }
project_root="$staging_root/project"
mkdir -p "$project_root"
xcodegen generate --spec "$repo_root/clients/macos/project.yml" --project "$project_root"
xcodebuild -project "$project_root/NarrasonMac.xcodeproj" -scheme Narrason \
  -configuration Release -derivedDataPath "$build_root/xcode" \
  NARRASON_MAC_SOURCE_ROOT="$repo_root/clients/macos" CODE_SIGNING_ALLOWED=NO \
  ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES build
ditto --norsrc --noextattr "$build_root/xcode/Build/Products/Release/Narrason.app" "$app_root"
[[ -d "$app_root/Contents/PlugIns/NarrasonControls.appex" ]] || { print -u2 "Missing Narrason Control Center extension."; exit 1; }
[[ -d "$app_root/Contents/Resources/Metadata.appintents" ]] || { print -u2 "Missing host App Intents metadata."; exit 1; }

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
codesign --force --sign "${codesign_identity:--}" \
  --entitlements "$repo_root/clients/macos/NarrasonControls/NarrasonControls.entitlements" \
  "$app_root/Contents/PlugIns/NarrasonControls.appex"
if [[ -n "$codesign_identity" ]]; then
  # The free folder-picker workflow must not register an app-owned iCloud container.
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :NarrasonUseAppICloudContainer' "$app_root/Contents/Info.plist" 2>/dev/null || true)" == "true" ]]; then
    codesign --force --sign "$codesign_identity" --entitlements "$package_root/NarrasonMenuBar.entitlements" "$app_root"
  else
    codesign --force --sign "$codesign_identity" "$app_root"
  fi
else
  # Local builds cannot use restricted iCloud entitlements with ad-hoc signing.
  codesign --force --sign - "$app_root"
fi
codesign --verify --deep --strict "$app_root"
rm -rf "$destination_app"
ditto --norsrc --noextattr "$app_root" "$destination_app"
xattr -cr "$destination_app"
codesign --verify --deep --strict "$destination_app"
echo "$destination_app"
