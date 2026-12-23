#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${L801_BUILD_PATH:-$PWD/Mac/L801 Studio 0.7.app}"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res"
mkdir -p "$res/pl.lproj" "$res/en.lproj" tmp/universal
echo '"NSLocalNetworkUsageDescription" = "Sprawdzanie stanu i drukowanie na wybranej drukarce Afinia L801 w sieci lokalnej.";' > "$res/pl.lproj/InfoPlist.strings"
echo '"NSLocalNetworkUsageDescription" = "Check your selected Afinia L801 and send confirmed print jobs on your local network.";' > "$res/en.lproj/InfoPlist.strings"
swift Mac/Distribution/Icon.swift tmp/universal/Studio.iconset
iconutil -c icns tmp/universal/Studio.iconset -o "$res/Studio.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>pl</string></array>
<key>CFBundleIconFile</key><string>Studio.icns</string>
<key>CFBundleExecutable</key><string>L801Studio</string>
<key>CFBundleIdentifier</key><string>local.affinia.L801Studio</string>
<key>CFBundleName</key><string>L801 Studio</string>
<key>CFBundleDisplayName</key><string>L801 Studio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundleShortVersionString</key><string>0.7</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSLocalNetworkUsageDescription</key><string>Check your selected Afinia L801 and send confirmed print jobs on your local network.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
for arch in arm64 x86_64; do
    swiftc -target "$arch-apple-macos14.0" -O Mac/src/{App,Language,Profiles,Protocol,Setup,Options,Engine,Proof,Preview,Printer,Library,LibraryUI}.swift -o "tmp/universal/L801Studio-$arch"
done
lipo -create tmp/universal/L801Studio-{arm64,x86_64} -output "$bin/L801Studio"
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$app"
else
    codesign --force --options runtime --sign - "$app"
fi
codesign --verify --strict "$app"
