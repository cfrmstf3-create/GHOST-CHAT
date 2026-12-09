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
1. GitHub deposundaki **Security → Advisories → Report a vulnerability** özel bildirim kanalını kullanın (`https://github.com/cfrmstf3-create/GHOST-CHAT/security/advisories/new`).
2. Mümkünse yeniden üretme adımlarını (PoC), etkilenen sürümü ve etki değerlendirmesini ekleyin.

## Yanıt ve Çözüm Süreleri (SLA)

- **İlk doğrulama yanıtı:** En geç **48 saat** içinde (OpenSSF gereksinimi ≤ 14 gün).
- **Kritik / Yüksek açıkların yamalanması:** En geç **7 gün** içinde.
- **Orta / Düşük açıkların yamalanması:** Bir sonraki planlı sürümde (≤ 30 gün).

## Kriptografik Kapsam, Üst Veriler ve Bilinen Sınırlamalar

| Akış / Veri | Koruma Düzeyi | Servislerin Görebildiği Üst Veri / Sınırlama |
|---|---|---|
| **1-e-1 Özel Mesajlar (DM)** | Uçtan uca şifreli (`X25519 + HKDF-SHA256 + AES-256-GCM`) | Mesaj metni sunucuda çözülmez; gönderen/alıcı UID, zaman damgası ve mesaj boyutu yönlendirme için görünür. |
| **Açık Sunucu Kanalları & Hikayeler** | Taşıma şifreli (TLS 1.2+) + GHOST GUARD moderasyonu | Topluluk moderasyonu ve arama işlevleri için uçtan uca şifreli değildir. |
| **P2P Ses / Görüntü Aramaları** | DTLS-SRTP + opsiyonel WebRTC FrameCryptor | Arama kurulum sinyali (arayan/aranan UID, süre) Firestore üzerinden geçer. |
| **SFU (LiveKit) Ses / Görüntü Odaları** | Taşıma şifreli (DTLS-SRTP) | Çoklu oda yönlendirmesi için SFU katmanından geçer; tam E2EE yalnızca desteklenen uçlarda aktiftir. |
| **Anahtar Değişimi & Kurtarma** | TOFU (Trust On First Use) + Safety Number | Karşı tarafın anahtarı değişirse uyarı gösterilir. Cihaz sıfırlandığında kullanıcı yedek parolası yoksa eski E2EE mesajlar kurtarılamaz. |

- **Taşıma Güvenliği:** TLS 1.2+/HTTPS + Sertifika Sabitleme (`pinned_http_client.dart`) + HMAC-SHA256 sabit zamanlı doğrulama.
- **Sunucu Kalkanı:** OWASP SQLi/XSS/Path Traversal WAF, Casbin RBAC/IDOR, Session Hijacking engeli, OpenPhish + YARA RAT tarayıcı.
- **Kişisel Veri Koruma:** 6698 sayılı KVKK teknik hazırlık belgeleri ([KVKK_COMPLIANCE.md](KVKK_COMPLIANCE.md)) — nihai hukuk/veri sorumlusu onayı üretim öncesi kontrol listesinde açıktır ([deploy/PRODUCTION_READINESS.md](deploy/PRODUCTION_READINESS.md)).
