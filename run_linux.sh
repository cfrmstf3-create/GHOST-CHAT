#!/usr/bin/env bash
# ==============================================================================
# GHOST CHAT - Linux Masaüstü Başlatıcı
# ==============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/ghost_chat"

# Ortam değişkenlerini ayarla: Flutter, Ninja ve yerel araçları PATH'e ekle
for p in "$HOME/.local/bin" "$HOME/flutter/bin" "/usr/local/bin" "$HOME/Masaüstü/GHOST_CHAT/.tools/bin" "$HOME/Masaüstü/GHOST_CHAT/.tools/flutter/bin"; do
    if [ -d "$p" ]; then
        export PATH="$p:$PATH"
    fi
done

echo "============================================="
echo "👻 GHOST CHAT - Linux GUI Başlatılıyor..."
echo "============================================="

# Parametre kontrolü
REBUILD=0
RUN_DEV=0

for arg in "$@"; do
    case "$arg" in
        -r|--rebuild)
            REBUILD=1
            ;;
        -d|--dev)
            RUN_DEV=1
            ;;
    esac
done

RELEASE_BIN="build/linux/x64/release/bundle/ghost_chat"

# Eğer geliştirme modu istendiyse flutter run ile başlat
if [ "$RUN_DEV" -eq 1 ]; then
    echo "⚙️ Geliştirici modunda başlatılıyor (flutter run)..."
    flutter run -d linux
    exit 0
fi

# Eğer kaynak kodlar ikili dosyadan daha yeniyse otomatik yeniden derle
if [ -f "$RELEASE_BIN" ] && [ "$REBUILD" -eq 0 ]; then
    NEWER_FILES=$(find lib -type f -newer "$RELEASE_BIN" 2>/dev/null | head -n 1)
    if [ -n "$NEWER_FILES" ]; then
        echo "🔄 Kaynak kodlarda değişiklik tespit edildi, yeniden derleniyor..."
        REBUILD=1
    fi
fi

if [ "$REBUILD" -eq 1 ] || [ ! -f "$RELEASE_BIN" ]; then
    echo "⚙️ Release sürümü derleniyor..."
    if ! flutter build linux --release; then
        echo "⚠️ Yeniden derleme tamamlanamadı!"
        if [ -f "$RELEASE_BIN" ]; then
            echo "ℹ️ Mevcut derlenmiş sürüm ile devam ediliyor..."
        else
            echo "❌ Çalıştırılabilir bir binary dosya bulunamadı."
            exit 1
        fi
    fi
fi

echo "⚡ Derlenmiş Release sürümü çalıştırılıyor..."
exec ./"$RELEASE_BIN"
