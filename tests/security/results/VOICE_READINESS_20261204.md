# Sesli Görüşme Hazırlık ve Test Raporu

Tarih: 2026-12-04 (Europe/Istanbul)
Proje: GHOST-CHAT

## Uygulanan değişiklikler

- Flutter uygulamasının varsayılan LiveKit token adresi, depodaki Firebase `livekitToken` HTTP fonksiyonuna yönlendirildi. `GHOST_LIVEKIT_TOKEN_ENDPOINT` ile ortam bazlı adres geçersiz kılma desteği korunuyor.
- Firebase `livekitToken` HTTP ve `createLivekitToken` callable fonksiyonlarına Secret Manager girdileri (`LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`) bağlandı.
- `ghost_chat/VOICE_SETUP.md` dosyasına Firebase secret tanımlama, fonksiyon dağıtımı ve iki cihazlı doğrulama yönergeleri eklendi. Gizli değerler kaynak koda veya bu rapora yazılmadı.

## Yerel doğrulama

- Firebase Functions TypeScript derlemesi: başarılı.
- Firebase Functions testleri: 10/10 geçti.
- Flutter `test/services/call_sfu_recovery_test.dart`: 9/9 geçti.
- Flutter `test/services/voice_and_webrtc_test.dart`: 11/11 geçti.
- Flutter statik analiz (değişen servis ve ilgili iki test): sorun yok.

Bu Flutter testleri mock/test ortamında servis davranışını doğrular. Gerçek cihazlar üzerinden medya taşındığını kanıtlamaz.

## Canlı ortam kontrolü ve engel

Önceki canlı kontrolünde yapılandırılmış Render token adresi ve Firebase `livekitToken` adresi HTTP 404 döndürdü. Firebase CLI fonksiyonları listeleme denemesi oturum açılmadığı için başarısız oldu. Bu nedenle fonksiyonun dağıtıldığını, LiveKit secret'larının tanımlandığını veya SFU bağlantısının çalıştığını doğrulayan canlı kanıt yoktur. İki cihaz arasında gerçek ses testi bu koşullarda tamamlanamaz.

## Sonraki doğrulama

1. Yetkili proje sahibi Firebase CLI'da `firebase login` yapmalı.
2. `ghost_chat/VOICE_SETUP.md` içindeki komutlarla LiveKit anahtarları CLI üzerinden Secret Manager'a girilmeli; anahtarlar sohbete/koda yapıştırılmamalı.
3. Doğru LiveKit URL'si ve hedef staging Firebase projesi seçilerek fonksiyon dağıtılmalı.
4. Uygulama iki gerçek cihazda, farklı ağlarda açılmalı; çağrı, mikrofon izni, iki yönlü ses, kapatma ve tekrar arama denenmeli.
5. Gerçek test tarihi, cihaz/ağ bilgisi, dağıtım kimliği ve log/ölçümler eklenmeden bu rapor bir sertifika veya resmi uygunluk belgesi değildir.

## Kanıtın kapsamı

Bu rapor yerel araçların test çıktılarının özetidir; bağımsız laboratuvar, Firebase, LiveKit veya bir sertifika kuruluşu tarafından verilmiş sertifika/rozet değildir. Başarı iddiası yalnızca yukarıdaki yerel derleme, test ve analiz sonuçlarıyla sınırlıdır.
