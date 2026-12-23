#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/Mac/L801 Studio 0.7.app"
name="L801-Studio-0.7-Universal"
mkdir -p tmp output
stage="$(mktemp -d "$PWD/tmp/pack.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
codesign --verify --deep --strict "$app"
archs="$(lipo -archs "$app/Contents/MacOS/L801Studio")"
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]]
if find "$app" -type f \( -iname '*.pdf' -o -iname '*.icm' -o -iname '*.prn' -o -iname '*.hdr' -o -iname '*.json' \) | grep -q .; then
    echo "Unexpected files in the application bundle" >&2
    exit 1
fi
ditto --noextattr --norsrc "$app" "$stage/L801 Studio.app"
ln -s /Applications "$stage/Applications"
cp Mac/Distribution/*.txt "$stage/"
dmg="$PWD/output/$name.dmg"
hdiutil create -quiet -ov -fs HFS+ -volname "L801 Studio 0.7" -srcfolder "$stage" -format UDZO "$dmg"
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    codesign --force --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$dmg"
fi
hdiutil verify -quiet "$dmg"
(cd output && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
