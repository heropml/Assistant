#!/bin/zsh

set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
APP="${PROJECT_DIR}/dist/RightClickAssistant.app"
EXTENSION="${APP}/Contents/PlugIns/RightClickFinderExtension.appex"
ZIP="${PROJECT_DIR}/dist/RightClickAssistant-macOS.zip"
VERIFY_DIR="$(mktemp -d "${TMPDIR:-/tmp}/RightClickAssistantVerify.XXXXXX")"
trap '/bin/rm -rf "${VERIFY_DIR}"' EXIT
UNPACK_DIR="${VERIFY_DIR}/unpacked"
ENTITLEMENTS_FILE="${VERIFY_DIR}/entitlements.plist"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

"${PROJECT_DIR}/Scripts/build-local.sh"

xcodebuild \
  -project "${PROJECT_DIR}/RightClickAssistant.xcodeproj" \
  -scheme RightClickAssistant \
  -configuration Debug \
  -destination "generic/platform=macOS" \
  -derivedDataPath "${VERIFY_DIR}/DebugDerivedData" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM= \
  -quiet \
  build

if [[ -x "${LSREGISTER}" ]]; then
  "${LSREGISTER}" -u "${VERIFY_DIR}/DebugDerivedData/Build/Products/Debug/RightClickAssistant.app" >/dev/null 2>&1 || :
fi

"${PROJECT_DIR}/Scripts/test-core.sh"

/usr/bin/codesign --verify --deep --strict --verbose=2 "${APP}"
/usr/bin/codesign --verify --strict --verbose=2 "${EXTENSION}"
/usr/bin/codesign -d --entitlements :- "${EXTENSION}" > "${ENTITLEMENTS_FILE}" 2>/dev/null

APP_SIGNATURE_INFO="$(/usr/bin/codesign -d --verbose=4 "${APP}" 2>&1)"
EXTENSION_SIGNATURE_INFO="$(/usr/bin/codesign -d --verbose=4 "${EXTENSION}" 2>&1)"
[[ "${APP_SIGNATURE_INFO}" == *"Signature=adhoc"* && "${APP_SIGNATURE_INFO}" == *"TeamIdentifier=not set"* ]]
[[ "${APP_SIGNATURE_INFO}" == *"runtime"* ]]
[[ "${EXTENSION_SIGNATURE_INFO}" == *"Signature=adhoc"* && "${EXTENSION_SIGNATURE_INFO}" == *"TeamIdentifier=not set"* ]]
[[ "${EXTENSION_SIGNATURE_INFO}" == *"runtime"* ]]

/usr/bin/plutil -convert json -o - "${ENTITLEMENTS_FILE}" | /usr/bin/jq -e '
  .["com.apple.security.app-sandbox"] == true
  and .["com.apple.security.temporary-exception.shared-preference.read-write"] == ["com.local.RightClickAssistant.shared"]
  and (has("com.apple.security.temporary-exception.shared-preference.read-only") | not)
' >/dev/null

ARCHITECTURES="$(/usr/bin/lipo -archs "${APP}/Contents/MacOS/RightClickAssistant")"
[[ "${ARCHITECTURES}" == arm64 ]]
EXTENSION_ARCHITECTURES="$(/usr/bin/lipo -archs "${EXTENSION}/Contents/MacOS/RightClickFinderExtension")"
[[ "${EXTENSION_ARCHITECTURES}" == arm64 ]]

EXTENSION_POINT="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "${EXTENSION}/Contents/Info.plist")"
[[ "${EXTENSION_POINT}" == "com.apple.FinderSync" ]]

APP_ICON_FILE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "${APP}/Contents/Info.plist")"
APP_ICON_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "${APP}/Contents/Info.plist")"
[[ "${APP_ICON_FILE}" == "AppIcon" && "${APP_ICON_NAME}" == "AppIcon" ]]
[[ -f "${APP}/Contents/Resources/AppIcon.icns" ]]
APP_BUNDLE_MTIME="$(/usr/bin/stat -f '%m' "${APP}")"
APP_ICON_MTIME="$(/usr/bin/stat -f '%m' "${APP}/Contents/Resources/AppIcon.icns")"
(( APP_BUNDLE_MTIME >= APP_ICON_MTIME ))
[[ -f "${APP}/Contents/Resources/Assets.car" ]]
[[ -f "${EXTENSION}/Contents/Resources/Assets.car" ]]
APP_ASSET_INFO="$(/usr/bin/assetutil --info "${APP}/Contents/Resources/Assets.car")"
EXTENSION_ASSET_INFO="$(/usr/bin/assetutil --info "${EXTENSION}/Contents/Resources/Assets.car")"
for ASSETS in "${APP_ASSET_INFO}" "${EXTENSION_ASSET_INFO}"; do
  print -r -- "${ASSETS}" | /usr/bin/jq -e \
    'any(.[]; .Name == "AssistantMark" and .["Template Mode"] == "template")' >/dev/null
done
for ICON in AuroraIcon PineIcon SunsetIcon; do
  print -r -- "${APP_ASSET_INFO}" | /usr/bin/jq -e --arg name "${ICON}" \
    'any(.[]; .Name == $name and ((.["Template Mode"] // "original") == "original"))' >/dev/null
done
for ACTION_ICON_NAME in \
  "AuroraMark" \
  "PineMark" \
  "SunsetMark" \
  "ActionCopyPath" \
  "ActionNewTextFile" \
  "ActionTerminal"; do
  for ASSETS in "${APP_ASSET_INFO}" "${EXTENSION_ASSET_INFO}"; do
    print -r -- "${ASSETS}" | /usr/bin/jq -e --arg name "${ACTION_ICON_NAME}" \
      'any(.[]; .Name == $name and ((.["Template Mode"] // "original") == "original"))' >/dev/null
  done
done
for RESERVED_SYMBOL_NAME in \
  "point.topleft.down.to.point.bottomright.curvepath" \
  "doc.badge.plus" \
  "apple.terminal"; do
  print -r -- "${EXTENSION_ASSET_INFO}" \
    | /usr/bin/jq -e --arg name "${RESERVED_SYMBOL_NAME}" \
      'all(.[]; .Name != $name)' >/dev/null
done

mkdir -p "${UNPACK_DIR}"
/usr/bin/ditto -x -k "${ZIP}" "${UNPACK_DIR}"
/usr/bin/codesign --verify --deep --strict --verbose=2 "${UNPACK_DIR}/RightClickAssistant.app"

print "完整验证通过（配置、执行器、四套外观图标、图标缓存刷新标记、菜单栏/Finder 模板图标、动作原色图标、Debug/Release 代码、arm64 架构、嵌套扩展、本地签名、ZIP 解包）"
