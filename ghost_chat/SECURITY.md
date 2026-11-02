# Ghost Chat Security Architecture

Bu doküman, Ghost Chat uygulamasının güvenlik özelliklerini, build konfigürasyonlarını ve bilinen sınırlamaları açıklar.

---

## 📋 İçindekiler

1. [Güvenlik Özellikleri](#güvenlik-özellikleri)
2. [Code Obfuscation (Kod Gizleme)](#code-obfuscation-kod-gizleme)
3. [Güvenli Anahtar Depolama](#güvenli-anahtar-depolama)
4. [Veri Şifreleme](#veri-şifreleme)
5. [Build Komutları](#build-komutları)
6. [Bilinen Sınırlamalar](#bilinen-sınırlamalar)
7. [Güvenlik Açığı Bildirimi](#güvenlik-açığı-bildirimi)

---

## 🔒 Güvenlik Özellikleri

Ghost Chat, modern güvenlik standartlarını uygulayan çok katmanlı bir güvenlik mimarisi kullanır:

### 1. Uçtan Uca Şifreleme (E2EE)

#### Mesajlaşma (DM)
- **Protokol:** X25519 (Curve25519 ECDH) + AES-256-GCM
- **Anahtar Anlaşması:** Her cihaz kendi anahtar çiftini üretir (public key Firestore'da paylaşılır, private key cihazda kalır)
- **Anahtar Türetme:** HKDF-SHA256 ile paylaşılan secret key türetilir
- **Authenticated Encryption:** AES-GCM ile mesaj hem şifrelenir hem de bütünlüğü doğrulanır (AAD: sender|receiver UID)
- **TOFU (Trust On First Use):** İlk görülen public key kasada sabitlenir, değişirse kullanıcı uyarılır
- **Safety Number:** Signal benzeri 60 haneli doğrulama kodu (her iki tarafın karşılaştırması için)

**Sunucu ne görür:**
- Yalnızca `e2ee:v1:<base64url>` formatında opak veri paketi
- Mesaj metni, içerik, medya hiçbir zaman sunucuda çözülmez

**Implementasyon:** `lib/core/security/e2ee_service.dart`

#### Ses/Video Aramaları (WebRTC)
- **Media Encryption:** DTLS-SRTP (Datagram Transport Layer Security - Secure Real-time Transport Protocol)
- **Signaling:** WebSocket üzerinden şifreli sinyal alışverişi
- **STUN/TURN:** ICE candidate'ler için güvenli relay sunucuları
- **IP Leak Protection:** Direct P2P yerine her zaman TURN sunucusu üzerinden relay (opsiyonel)

**Implementasyon:** `lib/core/services/webrtc_service.dart`

### 2. Kimlik Doğrulama & Oturum Yönetimi

#### Multi-Factor Authentication (MFA)
- **TOTP (Time-based One-Time Password):** RFC 6238 standardı, 30 saniyelik zaman penceresi
- **Backup Kodlar:** 8 adet 8 haneli backup code (SHA-256 hash'leri sunucuda)
- **QR Code:** TOTP secret'i otomatik kurulum için (otpauth:// URI)

**Implementasyon:** `lib/core/services/mfa_service.dart`

#### Biometric Authentication (Passkeys / FIDO2 Uyumlu)
- **Android:** BiometricPrompt API (parmak izi, yüz tanıma, iris)
- **iOS:** LocalAuthentication (Touch ID, Face ID)
- **Windows:** Windows Hello
- **Fallback:** Cihazda biometric yoksa PIN/pattern

**Implementasyon:** `lib/core/services/biometric_service.dart`

#### Session Management
- **Access Token:** Kısa ömürlü (15-30 dakika), JWT formatı
- **Refresh Token:** Uzun ömürlü (30 gün), HTTP-Only cookie veya secure storage
- **Cihaz Takibi:** Kullanıcı tüm aktif oturumlarını görebilir ve istediğini uzaktan kapatabilir
- **Session ID:** Her oturum için benzersiz ID (revoke için)
- **IP & Device Info:** Oturum güvenliği için cihaz parmak izi

**Implementasyon:** `lib/core/services/session_service.dart`, `lib/core/services/token_service.dart`

### 3. Network Güvenliği

#### SSL Certificate Pinning
- **Issuer Pinning:** Google/Firebase servislerinin CA'sı doğrulanır (Google Trust Services, GlobalSign)
- **Fingerprint Pinning:** Custom backend'ler için SHA-256 parmak izi kontrolü
- **MITM Prevention:** Burp Suite, Fiddler, mitmproxy gibi proxy araçları engellenир
- **Enforced HTTPS:** Cleartext (HTTP) bağlantılar asla kabul edilmez

**Implementasyon:** `lib/core/security/pinned_http_client.dart`

**Kendi backend'inizi nasıl eklersiniz:** `lib/core/security/INTEGRATION_GUIDE.md`

#### Rate Limiting & DoS Protection
- **Backend:** express-rate-limit middleware (IP bazlı)
- **Auth Endpoints:** Brute-force koruması (5 başarısız deneme = 15 dakika block)
- **Message Endpoints:** Spam koruması (kullanıcı başına mesaj/dakika sınırı)

**Implementasyon:** `iyzico-backend/server.js` (Node.js + helmet + express-rate-limit)

### 4. Client-Side Güvenlik

#### Root / Jailbreak Detection (Opsiyonel)
- **Android:** su binary, Magisk, Xposed, SELinux checks
- **iOS:** Cydia, jailbreak files, sandbox escape tests
- **Current Status:** Stub implementation (gerçek algılama için paket entegrasyonu gerekli)

**Not:** Root algılama %100 güvenilir değildir ve bypass edilebilir. Tek savunma katmanı olarak kullanılmamalıdır.

**Entegrasyon rehberi:** `lib/core/security/INTEGRATION_GUIDE.md`

**Implementasyon:** `lib/core/security/root_detection_service.dart`

#### Code Obfuscation (Kod Gizleme)
- **Flutter Obfuscation:** Sınıf/fonksiyon isimleri karıştırılır (a, b, c, ...)
- **Symbol Stripping:** Debug sembolleri üretim build'inden çıkarılır
- **Split Debug Info:** Crash raporları için semboller ayrı dosyada tutulur
- **ProGuard/R8 (Android):** Bytecode shrinking ve obfuscation

**Build komutları aşağıda.**

---

## 🎭 Code Obfuscation (Kod Gizleme)

Obfuscation, uygulamanızın tersine mühendisliğini (reverse engineering) zorlaştırır. APK/IPA dosyası jadx, apktool, Hopper gibi araçlarla decompile edildiğinde kod okunaksız hale gelir.

### Android (APK/AAB)

#### Release Build (Obfuscated)
```bash
flutter build apk --release \
  --obfuscate \
  --split-debug-info=build/app/outputs/symbols/release-$(date +%Y%m%d-%H%M%S)
```

#### App Bundle (Google Play)
```bash
flutter build appbundle --release \
  --obfuscate \
  --split-debug-info=build/app/outputs/symbols/bundle-$(date +%Y%m%d-%H%M%S)
```

**Not:** `--split-debug-info` ile debug sembolleri ayrı bir dizine kaydedilir. Bu dosyaları **GÜVENLİ BİR YERDE SAKLAYIN** (crash raporlarını çözmek için gerekli).

#### ProGuard/R8 Ekleme (Opsiyonel, Ekstra Koruma)

`android/app/build.gradle` dosyasında:
```gradle
android {
    buildTypes {
        release {
            minifyEnabled true
            shrinkResources true
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
        }
    }
}
```

`android/app/proguard-rules.pro` dosyası oluşturun (Flutter + Firebase + WebRTC için):
```proguard
# Flutter
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Firebase
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# WebRTC
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# Gson (Firebase kullanır)
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.** { *; }

# Cryptography
-keep class org.bouncycastle.** { *; }
-dontwarn org.bouncycastle.**
```

### iOS (IPA)

#### Release Build (Obfuscated)
```bash
flutter build ios --release \
  --obfuscate \
  --split-debug-info=build/ios/symbols/release-$(date +%Y%m%d-%H%M%S)
```

#### Archive (App Store)
```bash
flutter build ipa --release \
  --obfuscate \
  --split-debug-info=build/ios/symbols/appstore-$(date +%Y%m%d-%H%M%S)
```

**iOS Ek Koruma:**
- Xcode'da `Build Settings > Strip Debug Symbols During Copy`: **YES**
- Xcode'da `Build Settings > Strip Linked Product`: **YES**
- Xcode'da `Build Settings > Enable Bitcode`: **NO** (Flutter uyumsuz)

### Linux / Windows

**⚠️ UYARI:** Flutter obfuscation şu anda **yalnızca Android ve iOS** için desteklenmektedir. Desktop platformlarda (Linux, Windows, macOS) obfuscation çalışmaz.

**Desktop build (obfuscation yok):**
```bash
flutter build linux --release
flutter build windows --release
```

**Alternatif koruma yöntemleri:**
- UPX packer (çalıştırılabilir dosya sıkıştırma)
- Enigma Protector (Windows için ticari packer)
- Custom symbol stripping

### Web

Web platformu JavaScript'e compile olur ve obfuscation otomatik yapılır (minification).

```bash
flutter build web --release
```

**Ek koruma:**
- `--dart2js-optimization=O4` (maksimum optimizasyon)
- `--source-maps` kullanmayın (production'da source map'leri gizleyin)

### Obfuscation Çıktısını Doğrulama

**Android:**
```bash
# APK'yı extract edin
unzip build/app/outputs/flutter-apk/app-release.apk -d /tmp/apk-extract

# jadx ile decompile edin
jadx /tmp/apk-extract/classes.dex -d /tmp/jadx-output

# Kod incelemesi (okunaksız olmalı)
cat /tmp/jadx-output/sources/com/ghostech/ghostchat/MainActivity.java
```

**Obfuscation başarılı ise:** Sınıf isimleri `a`, `b`, `c` gibi tek harflerdir.

**iOS:**
```bash
# IPA'yı extract edin
unzip build/ios/ipa/ghost_chat.ipa -d /tmp/ipa-extract

# Hopper Disassembler veya class-dump ile inceleme
class-dump /tmp/ipa-extract/Payload/Runner.app/Frameworks/App.framework/App
```

---

## 🔐 Güvenli Anahtar Depolama

Ghost Chat, tüm hassas verileri (private keys, tokens, passwords) işletim sisteminin güvenli kasasında saklar.

### Platform Bazlı Keystore

| Platform | Backend | Şifreleme |
|----------|---------|-----------|
| **Android** | Keystore + EncryptedSharedPreferences | Hardware-backed AES-256 (TEE/Secure Element) |
| **iOS** | Keychain | Hardware-backed (Secure Enclave on A7+) |
| **Windows** | Credential Manager | DPAPI (Data Protection API) |
| **Linux** | Secret Service API | GNOME Keyring / KWallet (AES-256) |
| **Web** | ❌ Not supported | Secure storage web'de yoktur |

**Implementasyon:** `lib/core/security/secure_storage_service.dart` (flutter_secure_storage paketi)

### Saklanan Veriler

- E2EE private keys (`e2ee.x25519.<uid>`)
- TOFU peer public keys (`e2ee.peer.<uid>.<peer_uid>`)
- MFA backup codes (hash'lenmiş)
- Access/refresh tokens
- Firebase auth tokens
- Biometric authentication keys

### Fallback Mekanizması

**Eğer OS kasası erişilemezse** (örn. Linux'ta keyring daemon çalışmıyorsa):
- Veriler **asla disk'e yazılmaz**
- Yalnızca RAM'de tutulur (memory-only mode)
- Uygulama kapatıldığında veriler kaybolur (kullanıcı tekrar giriş yapar)

**Güvenlik notu:** Bu durum `SecureStorageService.isVaultAvailable` ile kontrol edilebilir ve kullanıcıya uyarı gösterilebilir.

---

## 💾 Veri Şifreleme

### Sunucu Tarafı (Firestore)

**Google Cloud Firestore:**
- **Encryption at Rest:** Tüm veriler Google'ın sunucularında AES-256 ile şifrelenir (default)
- **Encryption in Transit:** TLS 1.3 ile şifreli iletim
- **Key Management:** Google tarafından yönetilir (CMEK opsiyonu mevcut)

**Referans:** [Firestore Encryption](https://cloud.google.com/firestore/docs/server-side-encryption)

### İstemci Tarafı

#### Mesaj İçerikleri
- **E2EE ile şifreli:** Mesajlar Firestore'a kaydedilmeden önce client-side'da şifrelenir
- **Sunucu asla görmez:** Firestore'da yalnızca `e2ee:v1:<base64>` paketi saklanır

#### Local Cache (Firestore Offline Persistence)
**⚠️ ŞU ANDA ŞİFRELİ DEĞİL:**
- Firestore SDK offline mode'da cache'i `sqflite` veya `IndexedDB`'de saklar
- Bu cache **düz metin** olarak disk'e yazılır
- Root'lu cihazlarda veya cihaz çalınırsa erişilebilir

**Gelecekte iyileştirme (Opsiyonel):**
```dart
// Isar database ile şifrelenmiş local storage
import 'package:isar/isar.dart';

final isar = await Isar.open(
  [MessageSchema, UserSchema],
  directory: dir.path,
  inspector: false,
  // ❌ Isar encryption henüz resmi olarak desteklenmiyor
  // Alternatif: sqlite3 + sqlcipher kullanılabilir
);
```

**Alternatif çözüm:** SQLCipher (sqlite3'ün şifreli versiyonu)
- `sqflite_sqlcipher` paketi ile entegrasyon
- AES-256-CBC şifreleme
- Performans etkisi: ~5-15% daha yavaş

**Neden şu anda yok:**
- Performans trade-off (şifreleme/decryption overhead)
- Firestore SDK'nın kendi cache mekanizması (özelleştirme zor)
- Çoğu kullanıcı için disk encryption (Android FileBasedEncryption, iOS Data Protection) yeterli

---

## 🛠️ Build Komutları

### Development Builds

**Android (Debug, no obfuscation):**
```bash
flutter run --debug
# veya
flutter build apk --debug
```

**iOS (Debug, no obfuscation):**
```bash
flutter run --debug
# veya
flutter build ios --debug
```

**Certificate pinning'i geçici olarak devre dışı bırakma:**
```bash
flutter run --dart-define=GHOST_PINNING=false
```

### Production Builds

**Android (Release + Obfuscated):**
```bash
# APK (sideload için)
flutter build apk --release --obfuscate --split-debug-info=build/symbols/android-$(date +%s)

# App Bundle (Google Play için)
flutter build appbundle --release --obfuscate --split-debug-info=build/symbols/android-bundle-$(date +%s)
```

**iOS (Release + Obfuscated):**
```bash
# IPA (App Store için)
flutter build ipa --release --obfuscate --split-debug-info=build/symbols/ios-$(date +%s)

# Manuel Xcode archive:
flutter build ios --release --obfuscate --split-debug-info=build/symbols/ios-$(date +%s)
# Sonra Xcode'da: Product > Archive
```

**Linux (Release, no obfuscation):**
```bash
flutter build linux --release
```

**Windows (Release, no obfuscation):**
```bash
flutter build windows --release
```

**Web (Release):**
```bash
flutter build web --release --dart2js-optimization=O4
```

### Crash Reporting (Sentry / Firebase Crashlytics)

**Debug sembollerini yükleyin:**
```bash
# Sentry CLI ile
sentry-cli upload-dif --org your-org --project ghost-chat build/symbols/android-XXXXXX

# Firebase Crashlytics için (Android)
# crashlytics.gradle otomatik yükler (app/build.gradle'da enable olmalı)
```

**⚠️ KRITIK:** Debug sembollerini (.so, .dSYM, .symbols) **GÜVENLİ BİR YERDE SAKLAYIN**. Bu dosyalar olmadan crash raporlarını çözemezsiniz.

---

## ⚠️ Bilinen Sınırlamalar

Ghost Chat güçlü güvenlik özellikleri sunar, ancak %100 güvenlik mümkün değildir. Aşağıdaki sınırlamaları kullanıcılara açıkça bildirin:

### 1. Root / Jailbreak Cihazlarda Güvenlik Garantisi Yok

**Sorun:**
- Root'lu Android veya jailbreak'li iOS cihazlarda OS güvenlik duvarları devre dışıdır
- Frida, Xposed, Magisk gibi araçlar runtime'da uygulamanızı manipüle edebilir
- SSL pinning bypass edilebilir (Frida scripts, Objection, etc.)
- Memory dump alınarak encryption key'ler çalınabilir

**Çözüm:**
- Root detection kullanın (RootDetectionService) ve kullanıcıyı uyarın
- Hassas işlemler için ek doğrulama (MFA, biometric) zorunlu kılın
- Backend'de cihaz risk skoru hesaplayın (root detection + IP reputation + behavior analysis)

### 2. Cihaz Çalınırsa / Kaybolursa

**Sorun:**
- E2EE private key'ler cihazda saklanır (OS keystore'da)
- Eğer cihaz unlock durumdayken çalınırsa, hırsız uygulamaya erişebilir
- Biometric authentication bypass edilebilir (cihaz önyükleme sırasında keystore unlock)

**Çözüm:**
- Kullanıcıya "Kayıp cihaz" özelliği sunun (tüm oturumları uzaktan kapat)
- Message retention policy (otomatik mesaj silme: 7/30/90 gün)
- Remote wipe özelliği (tüm E2EE key'leri sunucudan kaldır)

### 3. Grup Sohbetlerinde E2EE Yok (Şu Anda)

**Sorun:**
- Mevcut E2EEService yalnızca 1:1 DM'leri destekler
- Grup mesajları Firestore'da düz metin (veya sunucu tarafı şifreli) olarak saklanır

**Çözüm (Gelecek):**
- Megolm protokolü (Matrix/Signal grubu benzeri): her grup için paylaşılan grup anahtarı
- Sender Keys: her mesaj gönderen kendi key'i ile şifreler, alıcılar gönderenin public key'i ile çözer

### 4. Metadata Koruması Yok

**Sorun:**
- E2EE mesaj içeriğini korur, ama metadata'yı korumaz:
  - Kim kime mesaj gönderdi (sender UID, receiver UID)
  - Ne zaman gönderildi (timestamp)
  - Mesaj boyutu (cipher text length)
  - Online/offline durumu, last seen
  - IP adresi (Firebase Auth logları)

**Çözüm (Teorik, Zor):**
- Mix networks (Tor benzeri onion routing)
- Traffic padding (fake traffic enjekte ederek timing analysis'i engelleme)
- Anonymous credentials (ZKP ile kimlik doğrulama)

**Not:** Bu özellikler çok karmaşık ve performans etkisi yüksektir. Çoğu messaging uygulaması (Signal, WhatsApp) metadata'yı korumaz.

### 5. Code Obfuscation Runtime Analysis'i Engellemez

**Sorun:**
- Obfuscation static analysis'i (APK decompile) zorlaştırır
- Ama runtime'da memory dump, hooking, debugging hala mümkündür

**Çözüm:**
- Runtime integrity monitoring (freeRASP paketi)
- Anti-debugging checks
- Emulator detection
- Tamper detection (APK signature verification)

### 6. Web Platformunda Sınırlı Güvenlik

**Sorun:**
- Secure storage yok (localStorage şifresiz)
- Certificate pinning yok (browser kontrolünde)
- Code obfuscation sınırlı (JavaScript minification)
- Browser extensions uygulamayı manipüle edebilir

**Çözüm:**
- Web kullanıcılarını native app'e yönlendirin (daha güvenli)
- WebAuthn/FIDO2 kullanarak hardware security key zorunlu kılın
- CSP (Content Security Policy) headers ekleyin

### 7. Backup & Recovery Problemi

**Sorun:**
- E2EE key'ler cihazda → cihaz değiştirince eski mesajlar okunamaz
- OS backup'ları (Google Drive, iCloud) key'leri yedekleyebilir ama yeni cihazda restore sorunlu

**Çözüm (Mevcut):**
- Yeni cihazda yeni key pair oluşturulur, eski mesajlar erişilemez
- Kullanıcıya uyarı: "Yeni cihaz tespit edildi, eski mesajlar görüntülenemeyecek"

**Çözüm (Gelecek):**
- Key backup protokolü (Signal "Secure Value Recovery" benzeri)
- PIN/passphrase ile key'leri sunucuda şifreli sakla
- QR code ile cihaz transfer (WhatsApp benzeri)

---

## 🚨 Güvenlik Açığı Bildirimi

Eğer Ghost Chat'te bir güvenlik açığı keşfettiyseniz, lütfen **sorumlu açıklama (responsible disclosure)** prensibini takip edin:

### İletişim

**Email:** `security@ghostech.app`

**PGP Key:** (opsiyonel, şifreleme için)
```
-----BEGIN PGP PUBLIC KEY BLOCK-----
(Buraya gerçek PGP public key'inizi ekleyin)
-----END PGP PUBLIC KEY BLOCK-----
```

### Bildirim Süreci

1. **Bildirin:** Açığı detaylıca açıklayın (steps to reproduce, impact, proof-of-concept)
2. **Bekleme:** Bize 90 gün içinde yanıt verme ve düzeltme şansı verin
3. **Koordinasyon:** Public disclosure zamanlamasını birlikte kararlaştırırız
4. **Teşekkür:** Vulnerability Hall of Fame'de isminizi paylaşırız (isterseniz)

### Kapsam İçi

- Authentication bypass
- E2EE protocol weaknesses
- SSL pinning bypass yöntemleri
- Privilege escalation
- Remote code execution
- SQL injection, XSS (backend)
- Privacy leaks (metadata exposure)

### Kapsam Dışı

- Sosyal mühendislik saldırıları
- Physical access saldırıları (cihaz çalma)
- DDoS saldırıları
- Rate limiting bypass (brute-force)
- Third-party dependency vulnerabilities (Firebase, LiveKit, etc.)

### Bug Bounty

**Şu anda aktif bir bug bounty programımız yok.** Ancak ciddi açıklar için sembolik ödül verebiliriz (duruma göre).

---

## 📚 Ek Kaynaklar

- **E2EE Implementation:** `lib/core/security/e2ee_service.dart`
- **SSL Pinning:** `lib/core/security/pinned_http_client.dart`
- **Root Detection Integration:** `lib/core/security/INTEGRATION_GUIDE.md`
- **Backend Security:** `iyzico-backend/server.js` (helmet, rate-limit, CORS)
- **MFA/Biometric:** `lib/core/services/mfa_service.dart`, `lib/core/services/biometric_service.dart`

---

**Son Güncelleme:** 2025-01-XX  
**Versiyon:** 1.0.0  
**Lisans:** [Proje Lisansı]

---

**💡 Unutmayın:** Güvenlik bir yolculuktur, son durak değildir. Düzenli security audits, penetration testing ve kullanıcı eğitimi ile sürekli iyileştirin.
