#!/bin/bash
# GHOST CHAT Linux Runtime Script
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

FLUTTER_BIN="$(command -v flutter || echo /home/kpojk/flutter/bin/flutter)"

echo -e "${GREEN}👻 GHOST CHAT Linux Başlatılıyor...${NC}"

if [[ ! -f "ghost_chat/build/linux/x64/release/bundle/ghost_chat" ]]; then
    echo -e "${YELLOW}⚠️ Linux release derlemesi bulunamadı. Derleniyor...${NC}"
    (cd ghost_chat && "$FLUTTER_BIN" build linux --release)
fi

echo -e "${GREEN}✅ GHOST CHAT çalıştırılıyor...${NC}"
exec "$SCRIPT_DIR/ghost_chat/build/linux/x64/release/bundle/ghost_chat" "$@"
