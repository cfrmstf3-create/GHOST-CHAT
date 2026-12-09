# Staging akış doğrulaması

Bu runbook, `k6_ghost_chat_stress.js` içindeki tek kullanıcılı `flow` senaryosunu izole staging ortamında çalıştırır. Bu test gerçek Firebase, LiveKit, Storage veya iyzico servislerine yazabilir. Yalnızca ayrılmış test hesapları ve sandbox kimlik bilgileriyle çalıştırın; üretim hedefi kullanmayın.

## Ön koşullar

- Staging backend URL'si ve hedefi test etme yetkisi.
- İki geçici Firebase test hesabı (mesajlaşma için); Firebase ID token'ları güvenli CI secret/env üzerinden verilir.
- İsteğe bağlı akışlar için staging LiveKit, test Storage bucket ve iyzico sandbox yapılandırması.
- Test sırasında backend, Firebase, LiveKit ve Storage metrik/loglarına erişim; çalışmayı durduracak sorumlu kişi.
- k6 kurulu; Windows'ta `tests/load/run_k6_official.ps1` kullanılabilir.

GitHub Actions ile çalıştırmak için önce repo ayarlarında `staging` Environment'ını oluşturun ve required reviewer/deployment branch protection ayarlarını etkinleştirin. Bu Environment'a yalnızca staging değerlerini secret olarak ekleyin: `BASE_URL` (HTTPS), `K6_AUTH_TOKEN`, `K6_USER_UID`, `K6_RECEIVER_UID`, `K6_RECEIVER_TOKEN`; isteğe bağlı `K6_USER_EMAIL`. Secret'ları repo dosyasına veya issue/chat mesajına koymayın. Ardından Actions > **Staging Flow Check** > **Run workflow** ile başlatın. Bu workflow yalnızca tek VU `flow` profilini çalıştırır ve 14 gün saklanan, SHA-256 özetli artifact üretir. İsteğe bağlı upload/voice/payment kutularını açmadan önce ilgili staging servislerinin test bucket/sandbox'a bağlı olduğunu doğrulayın.

## 1. Önce düşük etkili fonksiyon koşusu

PowerShell örneği:

```powershell
$env:K6_TARGET_AUTHORIZED = 'true'
$env:K6_AUTH_TOKEN = '<sender-test-user-firebase-id-token>'
$env:K6_USER_UID = '<sender-test-user-uid>'
$env:K6_RECEIVER_UID = '<receiver-test-user-uid>'
$env:K6_RECEIVER_TOKEN = '<receiver-test-user-firebase-id-token>'
./tests/load/run_k6_official.ps1 -Profile flow -BaseUrl 'https://<staging-host>'
```

Mesaj kuyruğu ve token'lı WebSocket varsayılan akışta kontrol edilir. Bu, Firestore kalıcı mesajlarını veya uygulamanın Flutter arayüzünü ölçmez. İlk olarak yalnızca bu koşuyu çalıştırıp hata oranını, auth/mesaj başarı oranlarını, kuyruk temizliğini ve backend/Firebase loglarını inceleyin.

## 2. Harici servis kontrolleri (tek seferlik)

Akış başına tek VU ve bir çağrı kullanılır. Her birini ayrı koşuda açın:

```powershell
$env:K6_ENABLE_VOICE = 'true'
./tests/load/run_k6_official.ps1 -Profile flow -BaseUrl 'https://<staging-host>'
```

```powershell
$env:K6_ENABLE_UPLOAD = 'true'
./tests/load/run_k6_official.ps1 -Profile flow -BaseUrl 'https://<staging-host>'
```

```powershell
$env:K6_ENABLE_PAYMENT_SANDBOX = 'true'
$env:K6_IYZICO_SANDBOX_CONFIRMED = 'true'
./tests/load/run_k6_official.ps1 -Profile flow -BaseUrl 'https://<staging-host>'
```

Ödeme kontrolü yalnızca checkout başlatır; kart tahsilatı/callback/grant akışını kanıtlamaz. Ödeme tamamlamayı sağlayıcının sandbox kartı ve callback doğrulamasıyla ayrıca uçtan uca kontrol edin. LiveKit token testi gerçek ses/video medyasını ölçmez. Dosya testi Storage'a nesne yazar; temizlik politikasını doğrulayın.

## 3. Yük koşusu

Önce staging sahiplerinden zaman aralığı ve kapasite onayı alın, izleme panolarını açın ve bir durdurma eşiği belirleyin. Ardından sadece mesaj akışını açarak stress profilini çalıştırın:

```powershell
$env:K6_MESSAGE_FLOW = 'true'
./tests/load/run_k6_official.ps1 -Profile stress -BaseUrl 'https://<staging-host>'
```

Ödeme ve dosya yazımını yüksek VU koşusuna dahil etmeyin. Sistem hata oranı, gecikme, Firebase kota/limitleri, kuyruk büyümesi veya maliyet alarmı yükselirse koşuyu durdurun. Eşikler `tests/load/k6_ghost_chat_stress.js` içinde tanımlıdır.

## Kanıt ve sonuç

Her koşunun `tests/load/results/<UTC zaman damgası>/` çıktısını artifact olarak saklayın. Raporla birlikte commit SHA, staging sürümü, etkin bayraklar (token/secret değerleri değil), VU profili, servis metrikleri, hata özeti ve temizlik sonucunu kaydedin. Dış servislere ait test verilerini koşu sonrasında silin. Başarılı fonksiyon koşusu, üretim kapasitesi veya bağımsız güvenlik sertifikası sayılmaz.

## Üretime geçiş için insan doğrulaması

- Firebase Firestore/Storage/Realtime Database kurallarını staging'de Emulator Suite ile negatif ve pozitif kullanıcı rolleriyle sınayın; deploy edilmiş proje ve kuralların sürüm/hash'ini kaydedin.
- Yedekleme/geri yükleme tatbikatı, alarm alıcısı, olay müdahale sorumluları ve servis sağlayıcı anahtar rotasyonu için kanıt ekleyin.
- Gizli anahtarların CI/deploy secret store'da bulunduğunu ve log/artifact içine sızmadığını doğrulayın.
- KVKK aydınlatma, saklama/silme süreleri, veri işleyen sözleşmeleri ve yurt dışı aktarım değerlendirmesi için hukuk/veri sorumlusu onayı alın. Bu teknik runbook hukuki onay yerine geçmez.
