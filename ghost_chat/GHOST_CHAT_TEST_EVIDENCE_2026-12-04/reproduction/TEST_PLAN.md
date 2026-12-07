# GHOST CHAT — k6 Yük Testi ve Kanıt Planı

**Sürüm:** 4.3.0  
**Araç:** Grafana k6 OSS; bulut çalıştırması ayrıca Grafana Cloud hesabı ister.  
**Kapsam:** Backend HTTP/WS uçları ve test hesabıyla seçilen API akışları.

## Akış profilleri

| Profil | Yük | Kapsam | Not |
|---|---:|---|---|
| `smoke` | 25→50 VU | `/health`, `/metrics`, aralıklı WebSocket connection handshake | Firebase token verilmezse yalnızca socket açılışını ölçer; uygulama kimlik doğrulaması sayılmaz. |
| `stress` | 100→500→1.100 VU hedefi (en az 1.000 tepeyi ölçmek için pay) | Aynı temel HTTP/WS kontrolleri; `K6_MESSAGE_FLOW=true` ile gerçek mesaj enqueue/drain/ack | `K6_AUTH_TOKEN`, `K6_USER_UID`, `K6_RECEIVER_UID` gerekir. Raporlanan `vus.max` gerçek ölçülen tepedir. |
| `breakpoint` | 500→2.000→5.000→10.000 VU | Aynı backend kontrol ve isteğe bağlı mesaj akışı | Yalnızca izinli staging/ayrılmış kapasite ortamında. Tek bilgisayar bu sayıda VU üretemeyebilir; dağıtık/cloud load generator gerekir. |
| `flow` | 1 VU | Test kimliğiyle mesaj kuyruğu ve token'lı WebSocket; isteğe bağlı LiveKit token, tek dosya yükleme ve iyzico checkout başlatma | İşlevsel akış kontrolüdür; emulator/harici servis gecikmesi nedeniyle P95/P99 eşikleri uygulanmaz. Dış servis/depoya yazma ihtimali var; yalnızca izole test hesabı, bucket ve sandbox ile. |

### Gerçek E2E sınırları

- Mesaj akışı Firebase ID token kullanan backend `enqueue → drain → ack` yolunu çalıştırır; uygulamanın Flutter arayüzünü veya kalıcı Firestore mesajlarını ölçmez.
- LiveKit token kontrolü yalnızca token API'sini ölçer. Gerçek WebRTC ses/video medyası, ağ koşulları ve istemci ses kalitesi k6 protokol testiyle kanıtlanmış olmaz.
- Dosya yükleme gerçek `/api/upload` yoluna ve yapılandırılmış Firebase Storage'a yazar; ClamAV ve Storage test ortamında yapılandırılmış olmalıdır. IP başına 10 yükleme/saat limiti bulunduğu için bu akış 1 VU'da bir kez denenir ve yüksek VU testine dahil edilmez.
- Ödeme seçeneği iyzico checkout başlatır. Yalnızca `K6_ENABLE_PAYMENT_SANDBOX=true` **ve** `K6_IYZICO_SANDBOX_CONFIRMED=true` ise çalışır; test backend'inin iyzico sandbox anahtarlarıyla çalıştığını önceden doğrulayın. Bu akış kart ödemesinin tamamlandığını veya gerçek para tahsilatını test etmez.

## Çalıştırma

Önce hedef backend'i ve gerekli test bağımlılıklarını kurun. Yerel smoke:

```powershell
.\tests\load\run_k6_official.ps1 -Profile smoke -BaseUrl http://127.0.0.1:3000
```

Yük testi yalnızca size ait/izinli bir hedefe gönderilmelidir. Staging için hedef sahibinden izin, izole test verileri, izleme ve durdurma planı gerekir:

```powershell
$env:K6_TARGET_AUTHORIZED = 'true'
.\tests\load\run_k6_official.ps1 -Profile stress -BaseUrl https://STAGING_HOST
```

Mesaj akışını eklemek için test kullanıcısı Firebase ID token'ını ve UID'leri `K6_AUTH_TOKEN`, `K6_USER_UID`, `K6_RECEIVER_UID` ortam değişkenlerine verin. Farklı alıcı kullanılıyorsa `K6_RECEIVER_TOKEN` da gerekir. Kimlik bilgilerini dosyaya veya rapora yazmayın.

Düşük hacimli servis akışı:

```powershell
$env:K6_AUTH_TOKEN = '<test-user-firebase-id-token>'
$env:K6_USER_UID = '<test-user-uid>'
$env:K6_RECEIVER_UID = '<test-user-uid>'
.\tests\load\run_k6_official.ps1 -Profile flow -BaseUrl http://127.0.0.1:3000
```

Gerçek mesaj API akışını harici Firebase hesabı olmadan yerelde denemek için Auth Emulator'ı `firebase emulators:start --only auth --project demo-ghost-chat --config tests/load/firebase-auth-emulator.json` ile başlatın. Backend'i `FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099` ve `GCLOUD_PROJECT=demo-ghost-chat` ile çalıştırın. Yerel Auth Emulator REST `accounts:signUp` çağrısından alınan `idToken` ve `localId` değerlerini sırasıyla `K6_AUTH_TOKEN`, `K6_USER_UID`, `K6_RECEIVER_UID` olarak ayarlayıp `flow` profilini çalıştırın. Bu test yalnızca geçici mesaj kuyruğu API'sini sınar; Firestore mesaj kalıcılığını içermez. Üretimde `FIREBASE_AUTH_EMULATOR_HOST` başlatma güvenlik hatası verir.

`flow` içinde dış bağımlılıklar varsayılan olarak kapalıdır. Dosya depolama veya ödeme sağlayıcısı için ilgili `K6_ENABLE_UPLOAD` / `K6_ENABLE_PAYMENT_SANDBOX` değerini yalnızca sandbox konfigürasyonu doğrulandıktan sonra açın. Ses token kontrolü `K6_ENABLE_VOICE=true` ile açılır.

## Eşikler ve rapor

- HTTP hata oranı `< 1%`
- HTTP P95 `< 200 ms`, P99 `< 500 ms`
- WebSocket handshake başarı oranı `> 95%`
- Mesaj API akışı başarı oranı `> 95%` (flow/mesaj etkinleştirildiğinde)

Her koşu `tests/load/results/<UTC zaman damgası>/` altına k6 özet JSON, HTML rapor, konsol çıktısı ve SHA-256 dosya özetlerini yazar. Büyük yük testlerinde GB boyutuna çıkabilen ham olay akışı varsayılan olarak kapalıdır; `-CaptureRawMetrics` ile ayrıca istenebilir. Hash'ler dosya bütünlüğünü sonradan kontrol etmeye yarar; dosyanın kaynağını veya test sonucunun bağımsız onayını tek başına kanıtlamaz.

**Sertifikasyon durumu:** Bu depo/araç kendi başına Grafana, OWASP veya akredite test kuruluşu sertifikası vermez. k6, yük üretip ölçüm ve rapor çıktısı üretir. Grafana Cloud k6 üzerinden yapılan koşu da performans testi sonucudur; akredite uygunluk belgesi değildir. Dışarıda çalıştırılacak her test için hedef izni gerekir.
