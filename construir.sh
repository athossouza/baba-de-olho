#!/bin/zsh
# Compila "Babá de Olho.app" ao lado desta pasta.
set -e
cd "${0:A:h}"
APP="../Babá de Olho.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macosx26.0 main.swift -o "$APP/Contents/MacOS/BabaDeOlho"
cp pagina.html "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BabaDeOlho</string>
<key>CFBundleIdentifier</key><string>local.babadeolho</string>
<key>CFBundleName</key><string>Babá de Olho</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSCameraUsageDescription</key><string>Para mostrar o bebê no seu iPhone, só pelo seu Wi-Fi.</string>
<key>NSMicrophoneUsageDescription</key><string>Para você ouvir o bebê no seu iPhone, só pelo seu Wi-Fi.</string>
<key>NSLocalNetworkUsageDescription</key><string>Para enviar imagem e som ao seu iPhone pelo Wi-Fi.</string>
</dict></plist>
EOF
codesign --force --sign - "$APP"
echo "pronto"
