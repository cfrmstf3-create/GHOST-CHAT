#!/usr/bin/env bash
# =====================================================================
# GHOST CHAT - Linux x64 Self-Extracting (.sh) Kurulum Paketi Üretici
# =====================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$PROJECT_ROOT/.." && pwd)"
FLUTTER_BIN="${FLUTTER_BIN:-$(command -v flutter || echo /home/kpojk/flutter/bin/flutter)}"

cd "$PROJECT_ROOT"

echo "========================================================"
echo "  GHOST CHAT - Linux Release & .sh Installer Builder"
echo "========================================================"

echo "[1/3] Linux x64 Release derleniyor..."
"$FLUTTER_BIN" build linux --release

BUNDLE_DIR="$PROJECT_ROOT/build/linux/x64/release/bundle"
if [[ ! -x "$BUNDLE_DIR/ghost_chat" ]]; then
  echo "[HATA] Linux release binary bulunamadı: $BUNDLE_DIR/ghost_chat" >&2
  exit 1
fi

echo "[2/3] Paket arşivi hazırlanıyor..."
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -a "$BUNDLE_DIR/." "$STAGE_DIR/"
if [[ -f "$PROJECT_ROOT/assets/images/logo_transparent.png" ]]; then
  cp -f "$PROJECT_ROOT/assets/images/logo_transparent.png" "$STAGE_DIR/ghost_chat_icon.png"
fi

PAYLOAD_TGZ="$(mktemp --suffix=.tar.gz)"
tar -C "$STAGE_DIR" -czf "$PAYLOAD_TGZ" .

mkdir -p "$PROJECT_ROOT/dist"
OUT_SH="$REPO_ROOT/GHOST_CHAT_Linux_Kurulum_x64.sh"

echo "[3/3] Kendi kendine açılan kurulum dosyası oluşturuluyor: $OUT_SH"
cat > "$OUT_SH" <<'EOF_INSTALLER'
#!/usr/bin/env bash
# =====================================================================
# GHOST CHAT v2.6 - Linux x64 Kurulum Sihirbazı (Self-Extracting .sh)
# Kullanım:
#   ./GHOST_CHAT_Linux_Kurulum_x64.sh              # Kurar ve başlatır
#   ./GHOST_CHAT_Linux_Kurulum_x64.sh --no-launch  # Sadece kurar
#   ./GHOST_CHAT_Linux_Kurulum_x64.sh --verify     # Arşiv bütünlüğünü doğrular
#   ./GHOST_CHAT_Linux_Kurulum_x64.sh --uninstall  # Uygulamayı kaldırır
# =====================================================================
set -euo pipefail

APP_NAME="GHOST CHAT"
INSTALL_DIR="${GHOST_INSTALL_DIR:-$HOME/.local/opt/ghost-chat}"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor/256x256/apps"

GREEN='\033[0;32m'
PURPLE='\033[0;35m'
YELLOW='\033[1;33m'
NC='\033[0m'

MODE="${1:-install}"

if [ "$MODE" = "--uninstall" ]; then
  echo -e "${YELLOW}GHOST CHAT kaldırılıyor...${NC}"
  rm -rf "$INSTALL_DIR"
  rm -f "$BIN_DIR/ghost-chat"
  rm -f "$APPS_DIR/ghost-chat.desktop"
  rm -f "$ICON_DIR/ghost-chat.png"
  rm -f "$HOME/Masaüstü/ghost-chat.desktop" "$HOME/Desktop/ghost-chat.desktop" 2>/dev/null || true
  echo -e "${GREEN}✅ GHOST CHAT sistemden başarıyla kaldırıldı.${NC}"
  exit 0
fi

ARCHIVE_LINE="$(awk '/^__GHOST_ARCHIVE_BELOW__$/ {print NR + 1; exit 0;}' "$0")"
if [ -z "$ARCHIVE_LINE" ]; then
  echo "Hata: Kurulum arşivi bozuk veya eksik." >&2
  exit 1
fi

if [ "$MODE" = "--verify" ]; then
  tail -n +"$ARCHIVE_LINE" "$0" | tar -tzf - >/dev/null
  echo "✅ Arşiv bütünlüğü doğrulandı ($APP_NAME Linux x64)."
  exit 0
fi

echo -e "${PURPLE}======================================================${NC}"
echo -e "${PURPLE}   👻 GHOST CHAT v2.5 - Linux x64 Kurulum Sihirbazı   ${NC}"
echo -e "${PURPLE}======================================================${NC}"

mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$APPS_DIR" "$ICON_DIR"
echo "📦 Dosyalar çıkartılıyor: $INSTALL_DIR"
tail -n +"$ARCHIVE_LINE" "$0" | tar -xzf - -C "$INSTALL_DIR"
chmod +x "$INSTALL_DIR/ghost_chat"

if [ -f "$INSTALL_DIR/ghost_chat_icon.png" ]; then
  cp -f "$INSTALL_DIR/ghost_chat_icon.png" "$ICON_DIR/ghost-chat.png"
fi

cat > "$BIN_DIR/ghost-chat" <<WRAPPER
#!/usr/bin/env bash
exec "$INSTALL_DIR/ghost_chat" "\$@"
WRAPPER
chmod +x "$BIN_DIR/ghost-chat"

DESKTOP_FILE="$APPS_DIR/ghost-chat.desktop"
cat > "$DESKTOP_FILE" <<DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=GHOST CHAT
Comment=Uçtan uca şifreli yeni nesil mesajlaşma ve sesli topluluk platformu
Exec="$INSTALL_DIR/ghost_chat"
Icon=$ICON_DIR/ghost-chat.png
Terminal=false
Categories=Network;InstantMessaging;Chat;AudioVideo;
StartupWMClass=ghost_chat
DESKTOP
chmod +x "$DESKTOP_FILE"

for d in "$HOME/Masaüstü" "$HOME/Desktop"; do
  if [ -d "$d" ]; then
    cp -f "$DESKTOP_FILE" "$d/ghost-chat.desktop"
    chmod +x "$d/ghost-chat.desktop"
  fi
done

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS_DIR" 2>/dev/null || true

echo -e "${GREEN}✅ Kurulum tamamlandı!${NC}"
echo -e "   • Uygulama dizini : $INSTALL_DIR"
echo -e "   • Komut satırı    : $BIN_DIR/ghost-chat"
echo -e "   • Kaldırmak için  : $0 --uninstall"

if [ "$MODE" != "--no-launch" ] && { [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; }; then
  echo -e "${GREEN}🚀 GHOST CHAT başlatılıyor...${NC}"
  nohup "$INSTALL_DIR/ghost_chat" >/dev/null 2>&1 &
fi
exit 0
__GHOST_ARCHIVE_BELOW__
EOF_INSTALLER

cat "$PAYLOAD_TGZ" >> "$OUT_SH"
rm -f "$PAYLOAD_TGZ"
chmod +x "$OUT_SH"
cp -f "$OUT_SH" "$PROJECT_ROOT/dist/GHOST_CHAT_Linux_Kurulum_x64.sh"

echo "✅ Linux .sh kurulum paketi hazır: $OUT_SH"
ls -lh "$OUT_SH"
