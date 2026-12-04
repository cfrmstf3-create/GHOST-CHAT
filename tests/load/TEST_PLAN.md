# Ghost Chat — Resmi Yük & Stres Test Planı (Grafana k6)

**Sürüm:** 4.3.0  
**Araç:** Grafana k6 (JavaScript) + Prometheus Remote Write + Grafana Dashboard  
**Amaç:** Denetçiler, kurumsal müşteriler ve kapasite planlama için tekrarlanabilir, zaman damgalı ve ham verisi değişmez (SHA-256 doğrulamalı) resmi performans ve kırılma noktası (breakpoint) raporu üretmek.

---

## 1. Test Senaryoları

| Senaryo | Sanal Kullanıcı (VU) | Süre | Hedef Uç Noktalar | Amaç |
|---|---|---|---|---|
| **S1 — Taban (Baseline)** | 50 VU | 1 dk | `GET /health`, `GET /metrics` | Normal yükte temel P50/P95/P99 gecikmesi |
| **S2 — Kademeli Artış (Ramp-Up)** | 50 → 500 VU | 2 dk | HTTP + `WS /ws` (ping/presence) | Eşzamanlı bağlantı ölçeklenme eğrisi |
| **S3 — Ani Yük (Spike)** | 500 → 2.000 VU | 1 dk | HTTP + `POST /api/telemetry/error` + `WS /ws` | Ani trafik patlamasında dayanıklılık |
| **S4 — Kırılma Noktası (Breakpoint / Stress)** | 2.000 → 10.000 VU *(prod VPS profili)* | 3 dk | Tüm ana uç noktalar | Sistemin yavaşlama ve çökme sınırının tespiti |

---

## 2. Resmi Kabul Kriterleri (SLO / Thresholds)

- **HTTP P95 Gecikmesi:** `< 200 ms` (normal yük), `< 800 ms` (stres)
- **HTTP P99 Gecikmesi:** `< 500 ms` (normal yük)
- **Hata Oranı (`http_req_failed`):** `< %1.0`
- **WebSocket Bağlantı & ACK Başarısı:** `>= %99.0`

---

## 3. Ham Veri & Kanıt Arşivleme Politikası

Her resmi koşu `tests/load/run_k6_official.ps1` üzerinden çalıştırılır ve şu klasöre değiştirilmeden kaydedilir:

```text
tests/load/results/YYYYMMDD_HHMMSS/
├── k6_raw_metrics.json       # Değiştirilmemiş ham zaman damgalı k6 çıktı akışı
├── k6_summary.json           # Özet istatistikler (P50/P90/P95/P99, RPS, hata oranı)
├── k6_report.html            # Denetçiye sunulabilir görsel HTML/PDF raporu
├── console.log               # Ham terminal çıktısı
└── SHA256SUMS.txt            # Tüm kanıt dosyalarının kriptografik SHA-256 özetleri
```

## 4. Grafana Canlı Görselleştirme

```bash
# Prometheus Remote Write aktifken canlı Grafana izleme:
K6_PROMETHEUS_RW_SERVER_URL=http://localhost:9090/api/v1/write \
  k6 run -o experimental-prometheus-rw tests/load/k6_ghost_chat_stress.js
```
Grafana üzerinde `Ghost Chat — Grafana k6 Stres Testi` panosu (`deploy/platform/grafana/provisioning/dashboards/k6-stress-test.json`) anlık VU, RPS, P95/P99 gecikme ve kırılma noktasını canlı çizer.
