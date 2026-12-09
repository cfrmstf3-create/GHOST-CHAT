# Değişiklik Günlüğü (Changelog)

Bu proje [Semantic Versioning](https://semver.org/) ve [Keep a Changelog](https://keepachangelog.com/) standartlarını izler.

## [4.4.4] - 2026-12-09
### Düzeltildi
- Windows ve Linux sohbeti yaklaşık 2 saniyede bir yalnızca mesajları yeniler. Fotoğraf ve dosya Firebase Storage'a gider. Uzun ses kaydı belge yerine Storage adresinde durur.
- Karşı tarafın şifreleme anahtarı yoksa mesaj sohbette bekler ve anahtar yazılınca gönderilir. Kayıtlı anahtar silinmez.
- GIF araması Tenor anahtarı yokken Wikimedia Commons'a düşer.
- Durum paylaşımında yazı fotoğrafın üstüne yazılır ve kaydırılır. Müzik araması Deezer ile iTunes'u birleştirir; tam parça Spotify'da açılır.
- Farklı ağdaki sesli arama LiveKit rölesine 400 ms içinde geçer.

## [4.4.3] - 2026-12-07
### Düzeltildi
- Windows aramaları LiveKit SFU rölesini yeniden kullanır. `sfuDisabled` artık karşı tarafı da doğrudan bağlantıya kilitlemez. LiveKit yeniden bağlanma zamanlayıcısı oda kapatılarak atlanır ve arama P2P yedeğine döner.
- Karşı tarafın E2EE anahtarı sunucuda yoksa ona bir anahtar isteği yazılır. Uygulama açılınca bekleyen istek üzerine açık anahtar yeniden yayımlanır.

## [4.4.2] - 2026-12-07
### Düzeltildi
- E2EE açık anahtarı sunucuda yokken mesaj gönderilmez ve cihazda kayıtlı anahtar silinmez. Ağ hatası, anahtarın silinmesi sanılmaz. Kendi anahtarının yazımı birkaç kez yeniden denenir. MSSQL profilinde anahtar yoksa Firestore'daki açık anahtar da okunur.
- Sesli aramada TURN kimlik bilgisi soğuk başlayan sunucu için yeniden istenir ve gelirse ICE yenilenir. Windows aramaları LiveKit yeniden bağlanma çökmesi nedeniyle P2P'de kalır.

## [4.4.1] - 2026-12-07
### Düzeltildi
- Akış gönderisi paylaşılırken gönderim boyunca düğme ve içerik kilitlenir; tekrarlı paylaşımlar önlenir.
- Görsel/video yükleme hataları anlaşılır biçimde bildirilir ve bekleme göstergesi her durumda kapanır.

## [4.3.0] - 2026-12-04
### Eklendi
- **Resmi Stres Testi & Güvenlik Rozet Altyapısı:** Grafana k6 stres test paketi + Grafana panosu + SHA-256 ham veri arşivleyici, OpenSSF Best Practices uyumluluk belgeleri, SLSA Level 3 Build Provenance + SBOM, SonarCloud Quality Gate, GitHub CodeQL ve OWASP ZAP otomatik güvenlik taraması.
- **Sunucu Sahibi / Admin Yetkileri:** Sunucuya özel takma ad ve özel rütbe adı (`customRank`), üye atma (Kick), kalıcı ban ve süreli ban (10 dk / 1 saat / 24 saat / 7 gün).

### Düzeltildi
- `FirestoreRest` MSSQL geri düşüşü düzeltilerek tüm mevcut kullanıcılar, sunucular ve E2EE açık anahtarları geri yüklendi.
- `GhostMediaGalleryDialog` base64 `data:image` desteği eklendi (`Görsel yüklenemedi` düzeltildi).
- İlk giriş/kurulum sonrası eski bildirimlerin yeniden açılması engellendi.
- Ses kanallarında yeşil konuşma ışığı yalnızca gerçek konuşmada (`isSpeaking`) yanacak şekilde güncellendi.
- GHOST Guard kapatma anahtarı kaldırılarak zorunlu aktif hale getirildi.

## [4.2.0] - 2026-12-04
### Düzeltildi
- Windows giriş sonrası `ucrtbase.dll` (`0xc0000409`) çökmesi (`cloud_firestore: 6.2.0` + `cloud_firestore_platform_interface: 7.1.0` sabitlemesi ve masaüstü REST yönlendirmesi) giderildi.
- Masaüstü için gerçek tarayıcı yönlendirmeli Google OAuth girişi (`localhost` loopback + `POST /callback`) ve Inno Setup tek dosya Windows kurulum `.exe`'si eklendi.

## [4.1.0] - 2026-12-04
### Eklendi
- Sentry/KVKK PII maskelemeli canlı çökme telemetrisi, `npm run load-test` (2.443 req/s HTTP, 44 ms 100 WS ACK), Inno Setup + Authenticode imzalama betiği, VPS tek komut dağıtım betiği ve E2E arayüz testleri.

## [4.0.0] - 2026-12-04
### Eklendi
- Redis önbellek & oturum, Elasticsearch Türkçe arama, Elixir/BEAM (`manifold` + `erlpack`), Rust (`lil` kilitli Read-States), Python FastAPI ML & Krisp/RNNoise DSP, C++17 & Flutter Opus/AV1/VP9/VP8 medya motoru, Envoy Proxy, Prometheus/Grafana ve Docker/Kubernetes yığını.
