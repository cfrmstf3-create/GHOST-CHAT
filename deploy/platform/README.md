# Ghost Chat v4.0.0 — Kurumsal Çok-Dilli Mikroservis & Medya Altyapısı

Bu dizin Ghost Chat'in yüksek eşzamanlılık, düşük gecikme ve gözlemlenebilirlik yığınını tek komutla ayağa kaldırır:

| Katman | Teknoloji | Konum |
|---|---|---|
| API Ağ Geçidi & Yük Dengeleme | **Envoy Proxy** (L7, WebSocket, Circuit Breaker) | `deploy/platform/envoy/envoy.yaml` |
| Gerçek Zamanlı Gateway & Presence | **Elixir / Erlang BEAM VM** + **`manifold`** + **`erlpack`** | `deploy/elixir-gateway/` |
| Sıfır-GC Okunma Durumu (Read States) | **Rust (Axum)** + **`lil` sharded RwLock** | `deploy/rust-read-states/` |
| AI Moderasyon & Ses Gürültü Engelleme | **Python (FastAPI)** + **PyTorch/TensorFlow** + **Krisp/RNNoise DSP** | `deploy/python-ml-api/` |
| Düşük Gecikmeli Medya Motoru | **C++17** (**Opus FEC/DTX**, **AV1 / VP9 / VP8** SDP) | `deploy/cpp-media-engine/` |
| Önbellekleme & Oturum | **Redis 7** (TTL LRU + RESP2 istemcisi) | `iyzico-backend/infra/redisCache.js` |
| Tam-Metin Mesaj & Sunucu Arama | **Elasticsearch 8** (Türkçe karakter katlama) | `iyzico-backend/infra/elasticsearchClient.js` |
| İzleme & Metrikler | **Prometheus** (`/metrics`) + **Grafana** | `deploy/platform/prometheus/` & `grafana/` |
| Orkestrasyon | **Docker Compose** & **Kubernetes (HPA)** | `deploy/platform/docker-compose.enterprise.yml` & `k8s/` |

## Docker Compose ile Tek Komutta Başlatma
```bash
docker compose -f deploy/platform/docker-compose.enterprise.yml up -d --build
```
- Envoy Ingress: `http://localhost:8080`
- Prometheus: `http://localhost:9090`
- Grafana: `http://localhost:3001` (`admin` / `ghostchat-change-me`)

## Kubernetes Dağıtımı
```bash
kubectl apply -f deploy/platform/k8s/ghost-chat-stack.yaml
```
