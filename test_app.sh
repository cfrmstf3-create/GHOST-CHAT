#!/bin/bash

# Ghost Chat Test Script
# Bu script uygulamanın derlenip çalıştığını test eder

set -e

echo "═══════════════════════════════════════════════════════"
echo "   Ghost Chat - Test ve Kontrol Scripti"
echo "═══════════════════════════════════════════════════════"
echo ""

# Renkli çıktı için
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

cd "$(dirname "$0")/ghost_chat"

echo -e "${YELLOW}[1/5]${NC} Flutter kurulumu kontrol ediliyor..."
export PATH="$HOME/flutter/bin:$PATH"
if ! command -v flutter &> /dev/null; then
    echo -e "${RED}✗ Flutter bulunamadı!${NC}"
    echo "Lütfen Flutter'ı yükleyin: https://docs.flutter.dev/get-started/install"
    exit 1
fi
echo -e "${GREEN}✓ Flutter bulundu: $(flutter --version | head -1)${NC}"
echo ""

echo -e "${YELLOW}[2/5]${NC} Mikrofon ve kamera cihazları kontrol ediliyor..."
if arecord -l &> /dev/null; then
    echo -e "${GREEN}✓ Mikrofon cihazları bulundu${NC}"
    arecord -l | grep "card" | head -3
else
    echo -e "${RED}✗ Mikrofon bulunamadı${NC}"
fi

if v4l2-ctl --list-devices &> /dev/null; then
    echo -e "${GREEN}✓ Kamera cihazları bulundu${NC}"
    v4l2-ctl --list-devices | head -5
else
    echo -e "${YELLOW}⚠ Kamera bulunamadı (opsiyonel)${NC}"
fi
echo ""

echo -e "${YELLOW}[3/5]${NC} Kullanıcı izinleri kontrol ediliyor..."
if groups $USER | grep -q "audio"; then
    echo -e "${GREEN}✓ Audio grup izni mevcut${NC}"
else
    echo -e "${RED}✗ Audio grup izni eksik${NC}"
    echo "  Çözmek için: sudo usermod -a -G audio $USER"
fi

if groups $USER | grep -q "video"; then
    echo -e "${GREEN}✓ Video grup izni mevcut${NC}"
else
    echo -e "${RED}✗ Video grup izni eksik${NC}"
    echo "  Çözmek için: sudo usermod -a -G video $USER"
fi
echo ""

echo -e "${YELLOW}[4/5]${NC} Uygulama build kontrolü..."
BUILD_PATH="build/linux/x64/release/bundle/ghost_chat"
if [ -f "$BUILD_PATH" ]; then
    echo -e "${GREEN}✓ Release build mevcut${NC}"
    echo "  Yol: $BUILD_PATH"
    ls -lh "$BUILD_PATH"
else
    echo -e "${YELLOW}⚠ Release build bulunamadı${NC}"
    echo "  Build yapmak için: flutter build linux --release"
fi
echo ""

echo -e "${YELLOW}[5/5]${NC} Bağlantı testleri..."

# MQTT broker testi
if nc -zv -w 2 broker.emqx.io 1883 &> /dev/null; then
    echo -e "${GREEN}✓ MQTT broker (emqx.io) erişilebilir${NC}"
else
    echo -e "${RED}✗ MQTT broker (emqx.io) erişilemiyor${NC}"
fi

if nc -zv -w 2 broker.hivemq.com 1883 &> /dev/null; then
    echo -e "${GREEN}✓ MQTT broker (hivemq.com) erişilebilir${NC}"
else
    echo -e "${RED}✗ MQTT broker (hivemq.com) erişilemiyor${NC}"
fi

# STUN sunucu testi
if nc -uzv -w 2 stun.l.google.com 19302 &> /dev/null; then
    echo -e "${GREEN}✓ Google STUN sunucusu erişilebilir${NC}"
else
    echo -e "${YELLOW}⚠ STUN sunucu testi yapılamadı (UDP, normal)${NC}"
fi

echo ""
echo "═══════════════════════════════════════════════════════"
echo -e "${GREEN}Test tamamlandı!${NC}"
echo "═══════════════════════════════════════════════════════"
echo ""
echo "Uygulamayı çalıştırmak için:"
echo "  Debug:   flutter run -d linux"
echo "  Release: ./build/linux/x64/release/bundle/ghost_chat"
echo ""
echo "Sorun giderme için:"
echo "  - WEBRTC_DIAGNOSTIC.md dosyasını okuyun"
echo "  - FIXES_SUMMARY.md dosyasında çözümlere bakın"
echo ""
