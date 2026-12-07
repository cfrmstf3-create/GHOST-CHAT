#!/usr/bin/env bash
# Ghost Chat v4.1.0 - Tek Komut Canlı VPS (Ubuntu/Debian) Üretim Dağıtım Betiği
# Kullanım: sudo bash deploy/platform/deploy_vps.sh

set -euo pipefail

echo "🚀 Ghost Chat v4.1.0 Enterprise VPS kurulumu başlıyor..."

if ! command -v docker >/dev/null 2>&1; then
  echo "📦 Docker kuruluyor..."
  curl --proto '=https' --tlsv1.2 -fsSL https://get.docker.com | sh
  systemctl enable --now docker
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "❌ Docker Compose v2 bulunamadı."
  exit 1
fi

ENV_FILE="iyzico-backend/.env"
if [[ ! -f "$ENV_FILE" ]]; then
  echo "🔐 .env oluşturuluyor (.env.example tabanlı)..."
  cp iyzico-backend/.env.example "$ENV_FILE"
  echo "⚠️  Lütfen $ENV_FILE içinde FIREBASE_SERVICE_ACCOUNT, MSSQL_PASSWORD ve LIVEKIT_API_SECRET değerlerini doldurun."
fi

echo "🏗️  Tüm mikroservisler (Envoy, Node Backend, Redis, Elasticsearch, Elixir BEAM, Rust Read-States, Python ML, Prometheus, Grafana) başlatılıyor..."
docker compose -f deploy/platform/docker-compose.enterprise.yml up -d --build

echo "🩺 Sağlık kontrolü bekleniyor (10 sn)..."
sleep 10
curl -fsS http://127.0.0.1:8080/health && echo ""
echo "✅ Ghost Chat v4.1.0 canlı! Envoy: :8080 | Prometheus: :9090 | Grafana: :3001"
