#!/bin/zsh
# Compila "Babá de Olho.app" ao lado desta pasta.
set -e
cd "${0:A:h}"
APP="../Babá de Olho.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Universal: Apple Silicon e Intel.
BIN=$(mktemp -d)
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 main.swift -o "$BIN/arm64" &
P=$!
swiftc -O -swift-version 5 -target x86_64-apple-macosx14.0 main.swift -o "$BIN/x86_64"
wait $P
lipo -create "$BIN/arm64" "$BIN/x86_64" -output "$APP/Contents/MacOS/BabaDeOlho"
rm -rf "$BIN"
cp pagina.html "$APP/Contents/Resources/"
TMP=$(mktemp -d)
swift icone.swift "$TMP"
cp "$TMP/Icone.icns" "$APP/Contents/Resources/"
cp "$TMP/iphone.png" "$APP/Contents/Resources/"
rm -rf "$TMP"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BabaDeOlho</string>
<key>CFBundleIconFile</key><string>Icone</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>LSApplicationCategoryType</key><string>public.app-category.lifestyle</string>
<key>LSMultipleInstancesProhibited</key><true/>
<key>CFBundleIdentifier</key><string>local.babadeolho</string>
<key>CFBundleName</key><string>Babá de Olho</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSCameraUsageDescription</key><string>Para mostrar o bebê no seu iPhone ou em outro Mac, só pelo seu Wi-Fi.</string>
<key>NSMicrophoneUsageDescription</key><string>Para você ouvir o bebê no seu iPhone ou em outro Mac, só pelo seu Wi-Fi.</string>
<key>NSLocalNetworkUsageDescription</key><string>Para enviar imagem e som ao seu iPhone ou a outro Mac pelo Wi-Fi.</string>
</dict></plist>
EOF
codesign --force --sign - "$APP"
echo "pronto"
