# Güvenlik Politikası (Security Policy)

Ghost Chat kullanıcılarının gizliliği ve güvenliği en yüksek önceliğimizdir. Bu belge **OpenSSF Best Practices** güvenlik bildirim standartlarına uygun olarak hazırlanmıştır.

## Desteklenen Sürümler

| Sürüm | Güvenlik Desteği |
|---|---|
| `4.x` (Güncel) | ✅ Aktif destekleniyor |
| `3.9.x` | ⚠️ Yalnızca kritik güvenlik yamaları |
| `< 3.9` | ❌ Desteklenmiyor (lütfen güncelleyin) |

## Güvenlik Açığı Bildirimi

Lütfen güvenlik açıklarını herkese açık GitHub Issue olarak **açmayın**. Bunun yerine:
1. GitHub deposundaki **Security → Advisories → Report a vulnerability** özel bildirim kanalını kullanın (`https://github.com/gezgin1314/GHOST-CHAT/security/advisories/new`).
2. Mümkünse yeniden üretme adımlarını (PoC), etkilenen sürümü ve etki değerlendirmesini ekleyin.

## Yanıt ve Çözüm Süreleri (SLA)

- **İlk doğrulama yanıtı:** En geç **48 saat** içinde (OpenSSF gereksinimi ≤ 14 gün).
- **Kritik / Yüksek açıkların yamalanması:** En geç **7 gün** içinde.
- **Orta / Düşük açıkların yamalanması:** Bir sonraki planlı sürümde (≤ 30 gün).

## Kriptografi & Güvenlik Mimarisi

- **Uçtan Uca Şifreleme (E2EE):** X25519 anahtar anlaşması + AES-256-GCM + TOFU anahtar değişim kilidi + WebRTC FrameCryptor.
- **Taşıma Güvenliği:** TLS 1.2+/HTTPS + Sertifika Sabitleme (`pinned_http_client.dart`) + HMAC-SHA256 sabit zamanlı webhook doğrulaması.
- **Otomatik Tarama:** GitHub CodeQL (SAST), SonarCloud Quality Gate, OWASP ZAP (DAST), Dependabot ve SLSA Level 3 derleme kanıtı (`attest-build-provenance`).
- **Kişisel Veri Koruma:** 6698 sayılı KVKK uyumluluğu ([KVKK_COMPLIANCE.md](KVKK_COMPLIANCE.md)).
