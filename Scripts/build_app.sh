#!/bin/bash
# Builds build/termstats Desktop.app.
#
#   Scripts/build_app.sh [release|debug]      default: release
#
# Steps: the Rust core (Scripts/build_core.sh) -> swift build -> bundle (binary, Info.plist with
# the version from VERSION, de.lproj, AppIcon.icns, PkgInfo) -> codesign -> verify.
#
#   SIGN_IDENTITY   codesign identity (default "-" = ad-hoc). With ad-hoc signing macOS treats
#                   every rebuild as a new app and asks for the microphone permission again.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG="${1:-release}"
case "${CONFIG}" in
    release | debug) ;;
    *) echo "build_app.sh: unknown configuration '${CONFIG}' (release|debug)" >&2; exit 2 ;;
esac

cd "${ROOT_DIR}"
VERSION="$(tr -d '\n' < VERSION)"
if ! [[ "${VERSION}" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "build_app.sh: VERSION '${VERSION}' is not a plain semver" >&2
    exit 1
fi

echo "==> Rust core"
"${SCRIPT_DIR}/build_core.sh"

echo "==> swift build -c ${CONFIG}"
swift build -c "${CONFIG}" --product TermstatsDesktop
BIN="$(swift build -c "${CONFIG}" --show-bin-path)/TermstatsDesktop"

RES="${ROOT_DIR}/Sources/TermstatsDesktop/Resources"
APP="${ROOT_DIR}/build/termstats Desktop.app"
echo "==> Bundle ${APP} (${VERSION})"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/TermstatsDesktop"
cp "${RES}/Info.plist" "${APP}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "${APP}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VERSION}" "${APP}/Contents/Info.plist"
plutil -lint "${APP}/Contents/Info.plist" >/dev/null
cp -R "${RES}/de.lproj" "${APP}/Contents/Resources/"
if [ ! -f "${RES}/AppIcon.icns" ]; then
    # The .icns is committed; regenerate it when it is missing.
    echo "==> AppIcon.icns missing: drawing it (Scripts/make_icon.swift)"
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    swift "${SCRIPT_DIR}/make_icon.swift" "${ICONSET}"
    iconutil -c icns "${ICONSET}" -o "${RES}/AppIcon.icns"
    rm -rf "$(dirname "${ICONSET}")"
fi
cp "${RES}/AppIcon.icns" "${APP}/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "${APP}/Contents/PkgInfo"

IDENTITY="${SIGN_IDENTITY:--}"
echo "==> codesign (identity: ${IDENTITY})"
codesign --force --sign "${IDENTITY}" --timestamp=none "${APP}"
codesign --verify --strict --verbose=2 "${APP}"

echo "==> ${APP}"
