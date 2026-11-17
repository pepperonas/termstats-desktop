#!/bin/bash
# Installs build/termstats Desktop.app (run Scripts/build_app.sh first) and starts it.
#
#   Scripts/install_app.sh
#
# Stops a running copy (pkill - no AppleScript, no synthetic events), copies the bundle to
# /Applications (or ~/Applications when /Applications is not writable), signs it there again and
# starts it in the background (open -g, no activation). Launch at Login is NOT switched on here:
# that is the menu-bar item's "Launch at Login".
#
# Signing identity, first that exists: $SIGN_IDENTITY, the keychain identity
# "termstats-desktop-local" (README: how to create it once), else ad-hoc ("-").
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
NAME="termstats Desktop.app"
BUILT="${ROOT_DIR}/build/${NAME}"
LOCAL_IDENTITY="termstats-desktop-local"

if [ ! -d "${BUILT}" ]; then
    echo "install_app.sh: ${BUILT} not found - run Scripts/build_app.sh first" >&2
    exit 1
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    IDENTITY="${SIGN_IDENTITY}"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "\"${LOCAL_IDENTITY}\""; then
    IDENTITY="${LOCAL_IDENTITY}"
else
    IDENTITY="-"
fi

DEST_DIR="/Applications"
if [ ! -w "${DEST_DIR}" ]; then
    DEST_DIR="${HOME}/Applications"
    mkdir -p "${DEST_DIR}"
fi
TARGET="${DEST_DIR}/${NAME}"

if pgrep -x TermstatsDesktop >/dev/null; then
    echo "==> Stopping the running copy"
    pkill -x TermstatsDesktop || true
    for _ in $(seq 1 50); do
        pgrep -x TermstatsDesktop >/dev/null || break
        sleep 0.1
    done
    if pgrep -x TermstatsDesktop >/dev/null; then
        echo "install_app.sh: TermstatsDesktop did not stop" >&2
        exit 1
    fi
fi

echo "==> Installing to ${TARGET}"
rm -rf "${TARGET}"
ditto "${BUILT}" "${TARGET}"
echo "==> codesign (identity: ${IDENTITY})"
codesign --force --sign "${IDENTITY}" --timestamp=none "${TARGET}"
codesign --verify --strict --verbose=2 "${TARGET}"

echo "==> Starting (in the background)"
open -g "${TARGET}"
echo "==> ${TARGET} - quit it from its menu-bar item"
