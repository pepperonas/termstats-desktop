#!/bin/bash
# Packages a release: builds the app (release) and zips it.
#
#   Scripts/package_release.sh v0.1.0
#
# The tag must be "v" + the content of VERSION. Output in build/release/:
#   termstats-Desktop-<tag>-macOS-arm64.zip   (ditto, keeps the signature and metadata)
#   termstats-Desktop-<tag>-macOS-arm64.zip.sha256
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TAG="${1:-}"
VERSION="$(tr -d '\n' < "${ROOT_DIR}/VERSION")"

if [ -z "${TAG}" ]; then
    echo "usage: Scripts/package_release.sh v${VERSION}" >&2
    exit 2
fi
if [ "${TAG}" != "v${VERSION}" ]; then
    echo "package_release.sh: tag ${TAG} does not match VERSION ${VERSION} (expected v${VERSION})" >&2
    exit 1
fi

"${SCRIPT_DIR}/build_app.sh" release

APP="${ROOT_DIR}/build/termstats Desktop.app"
OUT="${ROOT_DIR}/build/release"
ZIP="termstats-Desktop-${TAG}-macOS-arm64.zip"
rm -rf "${OUT}"
mkdir -p "${OUT}"

echo "==> ${ZIP}"
ditto -c -k --keepParent "${APP}" "${OUT}/${ZIP}"
(cd "${OUT}" && shasum -a 256 "${ZIP}" > "${ZIP}.sha256")
cat "${OUT}/${ZIP}.sha256"
