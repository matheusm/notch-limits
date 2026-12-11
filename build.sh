#!/bin/zsh
# Compila e empacota o NotchLimits.app
#   ./build.sh          → instala em ~/Applications e abre
#   ./build.sh --dist   → gera dist/NotchLimits.dmg e dist/NotchLimits.zip (universal: Apple Silicon + Intel)
set -e
cd "$(dirname "$0")"

# lint rígido antes de compilar (o CI exige; localmente só avisa se o SwiftLint não estiver instalado)
if command -v swiftlint >/dev/null; then
  swiftlint lint --strict --quiet
else
  echo "⚠︎ SwiftLint não encontrado (brew install swiftlint); pulando o lint" >&2
fi

VERSION="$(git describe --tags --abbrev=0 2>/dev/null || true)"
VERSION="${VERSION#v}"
VERSION="${VERSION:-1.0.0}"

# monta o .app a partir de um binário: make_bundle <binário> <destino.app>
make_bundle() {
  local bin="$1" app="$2"
  rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$bin" "$app/Contents/MacOS/NotchLimits"

  # ícone do app a partir de assets/logo.png
  local iconset="$(mktemp -d)/AppIcon.iconset" && mkdir -p "$iconset"
  for s in 16 32 128 256 512; do
    sips -z $s $s assets/logo.png --out "$iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) assets/logo.png --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.martins.notchlimits</string>
  <key>CFBundleName</key><string>Notch Limits</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>NotchLimits</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Show upcoming events and optional meeting reminders. Notch Limits never changes calendar events.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Show incomplete reminders and add to your default list when you choose.</string>
  <key>NSCameraUsageDescription</key><string>Show your camera in a preview that you start and stop.</string>
  <key>NSMicrophoneUsageDescription</key><string>Use your microphone only while you are dictating text in Text Tools.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Turn your speech into editable text on this Mac using on-device recognition.</string>
  <key>NSAppleEventsUsageDescription</key><string>Notch Limits reads and controls playback in the player you select.</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>Notch Limits reads battery levels from supported connected Bluetooth devices.</string>
</dict></plist>
PLIST
  mkdir -p "$app/Contents/Resources/pt.lproj" "$app/Contents/Resources/es.lproj"
  cat > "$app/Contents/Resources/pt.lproj/InfoPlist.strings" <<'STRINGS'
"NSCalendarsFullAccessUsageDescription" = "Mostra os próximos eventos e avisos de reunião opcionais. O Notch Limits nunca altera eventos.";
"NSRemindersFullAccessUsageDescription" = "Mostra lembretes pendentes e adiciona à lista padrão quando você solicitar.";
"NSCameraUsageDescription" = "Mostra sua câmera em uma prévia que você inicia e para.";
"NSMicrophoneUsageDescription" = "Usa o microfone apenas enquanto você dita texto nas Ferramentas de texto.";
"NSSpeechRecognitionUsageDescription" = "Transforma sua fala em texto editável neste Mac usando reconhecimento local.";
"NSAppleEventsUsageDescription" = "O Notch Limits lê e controla a reprodução no app que você escolher.";
"NSBluetoothAlwaysUsageDescription" = "O Notch Limits lê o nível de bateria de dispositivos Bluetooth conectados compatíveis.";
STRINGS
  cat > "$app/Contents/Resources/es.lproj/InfoPlist.strings" <<'STRINGS'
"NSCalendarsFullAccessUsageDescription" = "Muestra los próximos eventos y avisos de reunión opcionales. Notch Limits nunca modifica eventos.";
"NSRemindersFullAccessUsageDescription" = "Muestra recordatorios pendientes y añade a la lista predeterminada cuando lo solicites.";
"NSCameraUsageDescription" = "Muestra tu cámara en una vista previa que puedes iniciar y detener.";
"NSMicrophoneUsageDescription" = "Usa el micrófono solo mientras dictas texto en Herramientas de texto.";
"NSSpeechRecognitionUsageDescription" = "Convierte tu voz en texto editable en este Mac mediante reconocimiento local.";
"NSAppleEventsUsageDescription" = "Notch Limits lee y controla la reproducción en la app que elijas.";
"NSBluetoothAlwaysUsageDescription" = "Notch Limits lee la batería de dispositivos Bluetooth compatibles y conectados.";
STRINGS
  codesign --force -s - "$app"
}

if [[ "$1" == "--dist" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  rm -rf dist && mkdir -p dist
  make_bundle .build/apple/Products/Release/NotchLimits "dist/Notch Limits.app"

  ditto -c -k --keepParent "dist/Notch Limits.app" dist/NotchLimits.zip
  # DMG com fundo, ícones posicionados e atalho para Applications (dmgbuild escreve o layout sem automatizar o Finder)
  uvx dmgbuild -s assets/dmg/settings.py -D app="dist/Notch Limits.app" \
    -D volicon="dist/Notch Limits.app/Contents/Resources/AppIcon.icns" "Notch Limits" dist/NotchLimits.dmg >/dev/null
  shasum -a 256 dist/NotchLimits.zip dist/NotchLimits.dmg
  echo "v$VERSION pronto em dist/"
  exit 0
fi

swift build -c release
APP="$HOME/Applications/Notch Limits.app"
pkill -x NotchLimits 2>/dev/null || true
rm -rf "$HOME/Applications/NotchLimits.app"   # nome antigo, antes do espaço
make_bundle .build/release/NotchLimits "$APP"
open "$APP"
echo "Instalado em $APP"
