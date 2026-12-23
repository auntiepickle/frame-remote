#!/usr/bin/env bash
# check-entitlements.sh FrameRemote.ipa <app group>: does the signed app, and each extension in it, really have the group through
# which they share the frame's address, PIN and outbox? To be run on what was exported, before any upload. An app that was archived
# without a signature and signed only at the export can come out without it: it installs and starts, and only the share sheet
# knows no frame.
set -euo pipefail
[[ $# == 2 && -f $1 ]] || { echo "usage: $0 <app file> <app group>" >&2; exit 2; }
ipa=$1 group=$2
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
unzip -q "$ipa" -d "$dir"

failed=0 extensions=0
for bundle in "$dir"/Payload/*.app "$dir"/Payload/*.app/PlugIns/*.appex; do
  [[ -d "$bundle" ]] || continue
  [[ "$bundle" != *.appex ]] || extensions=$((extensions + 1))
  name="$(basename "$bundle")"
  codesign --verify --strict "$bundle" || { echo "::error::$name has no valid signature"; failed=1; continue; }
  codesign -d --entitlements - --xml "$bundle" > "$dir/entitlements.plist" 2> /dev/null || true
  # Python, because plutil reads the dots in these names as steps into the file.
  python3 -I - "$dir/entitlements.plist" "$name" "$group" <<'PY' || failed=1
import plistlib, sys
path, name, group = sys.argv[1:]
try:
    with open(path, "rb") as f:
        has = plistlib.load(f)
except Exception:
    has = {}
if group not in has.get("com.apple.security.application-groups", []):
    print("::error::%s is signed without the app group %s" % (name, group))
    sys.exit(1)
print("%s: the app group is there" % name)
PY
done
echo "$extensions extension(s) in this app"
exit "$failed"
