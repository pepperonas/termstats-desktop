#!/bin/sh
# Changes termstats-desktop's settings from outside and tells the running app to re-read them.
#
#   Scripts/setting.sh '{"theme":"nord","processes":false}'   merge a JSON fragment into the stored blob
#   Scripts/setting.sh --show                                  print the stored blob (JSON)
#   Scripts/setting.sh --reset                                 delete the blob (= every default)
#
# The settings are ONE JSON blob stored as Data under the key io.celox.termstats-desktop.settings
# in the defaults domain io.celox.termstats-desktop. Afterwards the distributed notification
# io.celox.termstats-desktop.reload is posted; the app reloads at once. No keystrokes involved.
set -eu
domain="io.celox.termstats-desktop"
key="io.celox.termstats-desktop.settings"

post_reload() {
    osascript -l JavaScript -e 'ObjC.import("Foundation");
        $.NSDistributedNotificationCenter.defaultCenter
         .postNotificationNameObjectUserInfoDeliverImmediately("io.celox.termstats-desktop.reload", $(), $(), true)' >/dev/null
}

case "${1:-}" in
    "" | -h | --help)
        sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
        exit 0 ;;
    --show)
        defaults export "$domain" - | python3 -I -c '
import plistlib, sys, json
plist = plistlib.loads(sys.stdin.buffer.read())
print(json.dumps(json.loads(plist.get(sys.argv[1], b"{}") or b"{}"), indent=2, sort_keys=True))' "$key"
        exit 0 ;;
    --reset)
        defaults delete "$domain" "$key" 2>/dev/null || true
        post_reload
        exit 0 ;;
esac

hex=$(defaults export "$domain" - | python3 -I -c '
import plistlib, sys, json
plist = plistlib.loads(sys.stdin.buffer.read())
try:
    current = json.loads(plist.get(sys.argv[1], b"{}") or b"{}")
    if not isinstance(current, dict):
        current = {}
except ValueError:
    current = {}
fragment = json.loads(sys.argv[2])
if not isinstance(fragment, dict):
    sys.exit("setting.sh: the fragment must be a JSON object")
current.update(fragment)
print(json.dumps(current, sort_keys=True, separators=(",", ":")).encode().hex())' "$key" "$1")
defaults write "$domain" "$key" -data "$hex"
post_reload
