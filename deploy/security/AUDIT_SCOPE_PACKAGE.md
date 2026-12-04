# Ghost Chat — Bağımsız Güvenlik & Yük Denetimi Kapsam Belgesi (TSE / ISO 27001 / OSCP)

Bu belge, yetkili ve bağımsız bir siber güvenlik denetim firmasından **resmi kaşeli/imzalı sızma testi (pentest) ve yük testi raporu** talep ederken doğrudan paylaşılabilecek teknik kapsam özetidir.

## 1. İncelenecek Varlıklar (Scope)
- **Mobil İstemci:** Ghost Chat Android (`.aab` / `.apk`, Flutter 3.50.1, v4.3.0)
- **Masaüstü İstemci:** Ghost Chat Windows x64 (`GhostChat_Setup_v4.3.0_x64.exe`)
- **Web & Hosting:** `https://ghost-chat-ae9f9.web.app` (Firebase Hosting)
- **Backend API & WebSocket:** `iyzico-backend` (Express + `/ws` FunXMPP/Erlpack + `/api/db/*` + `/api/kvkk/*` + `/api/moderation/*` + `/api/read-states/*` + `/api/telemetry/*`)
- **Mikroservis Platformu (Opsiyonel VPS Kapsamı):** Envoy Proxy, Redis, Elasticsearch, Elixir BEAM, Rust Read-States, Python ML API

## 2. Güvenlik ve Uyumluluk Hedefleri
1. **OWASP MASVS / OWASP API Top 10:** Kimlik doğrulama, yetkilendirme (IDOR), hız sınırlama, CORS, webhook HMAC-SHA256, dosya yükleme güvenliği.
2. **Kriptografi Doğrulaması:** X25519 + AES-256-GCM DM E2EE, TOFU anahtar değişim kilidi, WebRTC FrameCryptor.
3. **6698 Sayılı KVKK Uyumluluğu:** Açık rıza kayıtları, Madde 11 başvuru akışı, veri dışa aktarma, kalıcı imha ve PII maskeleme ([KVKK_COMPLIANCE.md](../../KVKK_COMPLIANCE.md)).
4. **Yük & Dayanıklılık:** Grafana k6 `stress` (1.000 VU) ve `breakpoint` (10.000 VU) profilleriyle P95/P99 gecikme ve kırılma noktası doğrulaması.

## 3. Hazır İç Kanıtlar (Ön İnceleme İçin)
- 197 Flutter birim/E2E testi + 10 Node.js backend testi (`0` hata)
- GitHub CodeQL (SAST), OWASP ZAP (DAST), SonarCloud Quality Gate ve SLSA Level 3 Build Provenance iş akışları
- Grafana k6 ham metrikleri + RFC 3161 kriptografik zaman damgalı PDF raporu
