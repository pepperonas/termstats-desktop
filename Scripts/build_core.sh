#!/bin/sh
# Builds core/target/release/libtermstats_desktop_core.a, the static library DesktopCore links.
# Run from anywhere; run it before `swift build`.
#
#   TERMSTATS_LOCAL=1       build against a local termstats checkout instead of the pinned commit
#   TERMSTATS_LOCAL_PATH    that checkout's native/ directory (default ../termstats/native,
#                           relative to this repository's root)
set -eu
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0

if [ "${TERMSTATS_LOCAL:-0}" = "1" ]; then
    local_path="${TERMSTATS_LOCAL_PATH:-../termstats/native}"
    case "$local_path" in
        /*) ;;
        *) local_path="$(pwd)/$local_path" ;;
    esac
    if [ ! -f "$local_path/Cargo.toml" ]; then
        echo "build_core.sh: no Cargo.toml in $local_path (set TERMSTATS_LOCAL_PATH)" >&2
        exit 1
    fi
    echo "build_core.sh: termstats-native from $local_path" >&2
    # A patched build rewrites core/Cargo.lock without the pinned git source; put the
    # committed one back afterwards so it never ends up in a commit.
    lock_backup="$(mktemp)"
    cp core/Cargo.lock "$lock_backup"
    trap 'cp "$lock_backup" core/Cargo.lock; rm -f "$lock_backup"' EXIT
    cargo build --release --manifest-path core/Cargo.toml \
        --config "patch.\"https://github.com/pepperonas/termstats\".termstats-native.path=\"$local_path\""
else
    cargo build --release --locked --manifest-path core/Cargo.toml
fi
