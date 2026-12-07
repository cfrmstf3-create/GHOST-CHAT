# Ghost Chat Security Integration Guide

Bu rehber, Ghost Chat uygulamasında güvenlik katmanlarının nasıl genişletileceğini ve opsiyonel güvenlik paketlerinin nasıl entegre edileceğini açıklar.

---

## 1. Root / Jailbreak Detection Entegrasyonu

### Genel Bakış

Root/jailbreak algılama, cihazın güvenlik duvarlarının aşılıp aşılmadığını anlamaya çalışan istemci tarafı bir heuristiktir. Bir güvenlik garantisi değildir; root gizleme ve jailbreak atlatma araçları tespiti aşabilir.

**Mevcut Durum:** `lib/core/security/root_detection_service.dart` Android'de bilinen `su`/Magisk/KernelSU yollarını ve `test-keys` işaretini, iOS'ta jailbreak dosyalarını ve sandbox dışına yazma olasılığını kontrol eder. Linux/macOS'ta süreç UID'sinin `0` olup olmadığını denetler. Windows'ta root kavramı uygulanmadığından `false` döner; web'de kontrol uygulanmaz. Bu kontrollerin varlığı, gerçek root'lu/jailbreak'li cihazlardaki yakalama oranını kanıtlamaz. Android ve iOS cihazlarında ayrıca fiziksel/emülatör doğrulaması yapılmalıdır.

Hata durumunda servis güvenli tarafta kalmak yerine `false` döndürür; bu nedenle sonuç “temiz cihaz” kanıtı olarak kullanılmamalı, yalnızca kullanıcı uyarısı için sinyal sayılmalıdır. Sunucu tarafı yetkilendirme ve anahtar koruması bu istemci kontrolüne dayandırılmamalıdır.

### Paket Seçenekleri

#### Seçenek 1: flutter_jailbreak_detection (Önerilen - Basit Projeler İçin)

**장점:**
- Hafif ve kullanımı kolay
- Temel root/jailbreak algılama
- Düşük false positive oranı
- MIT lisansı

**Kısıtlamalar:**
- Temel algılama yöntemleri (bypass edilebilir)
- Runtime integrity monitoring yok
- Debugger/emulator algılama yok

**Kurulum:**

1. `pubspec.yaml` dosyasına ekleyin:
```yaml
dependencies:
  flutter_jailbreak_detection: ^1.10.0
```

2. `lib/core/security/root_detection_service.dart` dosyasını güncelleyin:
```dart
import 'package:flutter_jailbreak_detection/flutter_jailbreak_detection.dart';

// isRooted() metodunu değiştirin:
Future<bool> isRooted() async {
  if (kIsWeb) return false;
  
  try {
    final jailbroken = await FlutterJailbreakDetection.jailbroken;
    final developerMode = await FlutterJailbreakDetection.developerMode;
    
    debugPrint('Root detection: jailbroken=$jailbroken, devMode=$developerMode');
    return jailbroken ?? false;
  } catch (e) {
    debugPrint('Root detection error: $e');
    // Hata durumunda false döndür (kullanıcıyı bloklamayalım)
    return false;
  }
}
```

3. Paketi kurun:
```bash
flutter pub get
```

#### Seçenek 2: freeRASP (Önerilen - Kurumsal Projeler İçin)

**장점:**
- Kurumsal seviye güvenlik (Talsec by ESET)
- Runtime integrity monitoring (dinamik kod değişikliği algılama)
- Debugger, emulator, repackaging tespiti
- Frida, Xposed, Magisk gibi bypass araçlarına karşı dayanıklı
- Düzenli güvenlik güncellemeleri

**Kısıtlamalar:**
- Daha karmaşık entegrasyon
- Daha ağır (uygulama boyutu artar)
- Bazı özelliklerde lisans gerekebilir

**Kurulum:**

1. `pubspec.yaml` dosyasına ekleyin:
```yaml
dependencies:
  freerasp: ^6.8.0
```

2. `lib/main.dart` dosyasında freeRASP'i başlatın:
```dart
import 'package:freerasp/freerasp.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // freeRASP konfigürasyonu
  final config = TalsecConfig(
    androidConfig: AndroidConfig(
      packageName: 'com.ghostech.ghostchat', // AndroidManifest.xml'den alın
      signingCertHashes: ['YOUR_APP_SIGNING_CERT_HASH'], // Aşağıda açıklandı
      supportedAlternativeStores: [], // Google Play dışı mağazalar
    ),
    iosConfig: IOSConfig(
      bundleIds: ['com.ghostech.ghostchat'], // Info.plist'ten alın
      teamId: 'YOUR_TEAM_ID', // Apple Developer Team ID
    ),
    watcherMail: 'security@ghostech.app', // Tehdit bildirimleri
    isProd: true, // Production modunda çalıştır
  );

  // Güvenlik callback'lerini ayarla
  final callback = ThreatCallback(
    onRootDetected: () => _handleSecurityThreat('Root detected'),
    onDebuggerDetected: () => _handleSecurityThreat('Debugger detected'),
    onEmulatorDetected: () => _handleSecurityThreat('Emulator detected'),
    onTamperDetected: () => _handleSecurityThreat('App tampered'),
    onHookDetected: () => _handleSecurityThreat('Hooking detected'),
    onDeviceBindingDetected: () => _handleSecurityThreat('Device binding changed'),
  );

  await Talsec.instance.start(config, callback);
  
  runApp(const MyApp());
}

void _handleSecurityThreat(String threat) {
  debugPrint('🚨 Security threat: $threat');
  // Burada kullanıcıya uyarı göster, hassas özellikleri kapat, vb.
}
```

3. Android sertifika hash'ini alın:
```bash
# Debug için:
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android | grep SHA256

# Release için (kendi keystore'unuz):
keytool -list -v -keystore /path/to/your/keystore.jks -alias your_alias | grep SHA256
```

4. `lib/core/security/root_detection_service.dart` güncellemesi:
```dart
Future<bool> isRooted() async {
  if (kIsWeb) return false;
  
  // freeRASP ile root algılama ThreatCallback üzerinden yapılır
  // Bu metod sadece durumu döndürmek için kullanılabilir
  
  // Opsiyonel: State management ile tehdit durumunu takip edin
  return false; // freeRASP aktif ise callback'ler otomatik çalışır
}
```

### Güvenlik Stratejisi: Root Algılandığında Ne Yapmalı?

**❌ Yapılmaması Gerekenler:**
- Uygulamayı tamamen bloklamak (kötü kullanıcı deneyimi)
- Kullanıcıyı suçlayıcı mesajlar göstermek
- Gizlice veri toplamak

**✅ Önerilen Yaklaşımlar:**

1. **Soft Warning (Önerilen):**
```dart
if (await RootDetectionService.instance.isRooted()) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Güvenlik Uyarısı'),
      content: const Text(
        'Cihazınızın güvenlik duvarları değiştirilmiş görünüyor (root/jailbreak). '
        'Bu durumda uygulamanız üçüncü taraf yazılımlar tarafından izlenebilir. '
        'Devam etmek kendi sorumluluğunuzdadır.'
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anladım, Devam Et'),
        ),
      ],
    ),
  );
}
```

2. **Feature Restriction:**
```dart
class FeatureGate {
  static bool canUsePayments() {
    // Ödeme özelliğini yalnızca güvenli cihazlarda aç
    return !RootDetectionService.instance.isRooted();
  }
  
  static bool canShareFiles() {
    // Dosya paylaşımını güvenli cihazlarla sınırla
    return !RootDetectionService.instance.isRooted();
  }
}
```

3. **Backend Risk Scoring:**
```dart
// Oturum açarken backend'e cihaz durumunu bildir
Future<void> login(String email, String password) async {
  final isRooted = await RootDetectionService.instance.isRooted();
  
  final response = await http.post(
    Uri.parse('$baseUrl/auth/login'),
    body: jsonEncode({
      'email': email,
      'password': password,
      'device_info': {
        'is_rooted': isRooted,
        'platform': Platform.operatingSystem,
        // ... diğer bilgiler
      }
    }),
  );
  
  // Backend bu bilgiyi risk skoruna dahil edebilir
  // Örn: root'lu cihazlarda MFA zorunlu tutabilir
}
```

### False Positive Yönetimi

Root algılama bazen yanlış sonuçlar verebilir:

- **Custom ROM'lar:** LineageOS, Pixel Experience gibi AOSP tabanlı ROM'lar
- **Developer Cihazlar:** USB debugging aktif, adb authorized
- **Emülatörler:** Android Studio emülatörleri
- **Eski Cihazlar:** Güncel güvenlik yamaları olmayan cihazlar

**Çözüm:**
```dart
// Kullanıcıya itiraz etme şansı verin
if (isRooted) {
  final proceed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Cihaz Doğrulaması'),
      content: const Text(
        'Cihazınız güvenlik kontrolünden geçemedi. '
        'Eğer bu bir hata olduğunu düşünüyorsanız, '
        '"Yine de devam et" seçeneğini kullanabilirsiniz.'
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Çıkış Yap'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Yine de Devam Et'),
        ),
      ],
    ),
  );
  
  if (proceed != true) {
    // Kullanıcı çıkış yapmayı seçti
    await AuthService.instance.logout();
    return;
  }
}
```

---

## 2. Custom Backend için SSL Certificate Pinning

Ghost Chat varsayılan olarak Google/Firebase servislerini pinler. Kendi backend'inizi kullanıyorsanız, sertifika parmak izini (fingerprint) ekleyerek MITM saldırılarını engelleyebilirsiniz.

### Adım 1: Sertifika Parmak İzini Alın

**Linux/macOS:**
```bash
openssl s_client -connect api.ghostech.app:443 </dev/null 2>/dev/null \
  | openssl x509 -outform DER \
  | sha256sum \
  | cut -d' ' -f1
```

**Windows (PowerShell):**
```powershell
$cert = (New-Object System.Net.Sockets.TcpClient("api.ghostech.app", 443)).
  GetStream().AuthenticateAsClient("api.ghostech.app", $null, "Tls12", $false).
  RemoteCertificate
[System.BitConverter]::ToString(
  [System.Security.Cryptography.SHA256]::Create().ComputeHash($cert.Export("Cert"))
).Replace("-", "").ToLower()
```

**Örnek Çıktı:**
```
a1b2c3d4e5f6789012345678901234567890abcdef1234567890abcdef123456
```

### Adım 2: Fingerprint'i PinnedHttpClient'a Ekleyin

`lib/core/security/pinned_http_client.dart` dosyasını açın ve `fingerprints` map'ine ekleyin:

```dart
static const Map<String, List<String>> fingerprints = {
  // Örnek: Kendi backend'iniz
  'api.ghostech.app': [
    'a1b2c3d4e5f6789012345678901234567890abcdef1234567890abcdef123456',
  ],
  
  // Birden fazla fingerprint (sertifika rotation için):
  'api.example.com': [
    'old_cert_fingerprint_here', // Mevcut sertifika
    'new_cert_fingerprint_here', // Yeni sertifika (henüz aktif değil)
  ],
  
  // Subdomain'ler için wildcard çalışır:
  'backend.ghostech.app': [
    'another_fingerprint_here',
  ],
};
```

### Adım 3: Test Edin

```dart
// Test kodu (örn. main.dart içinde)
Future<void> testPinning() async {
  try {
    final response = await SecureHttp.client.get(
      Uri.parse('https://api.ghostech.app/health'),
    );
    debugPrint('Pinning OK: ${response.statusCode}');
  } on CertificatePinningException catch (e) {
    debugPrint('🚨 Pinning FAILED: $e');
    // Burp Suite veya mitmproxy ile MITM denemesi yapıldıysa bu hata fırlar
  }
}
```

### Sertifika Rotation (Yenileme) Stratejisi

SSL sertifikaları genellikle 1-2 yılda bir yenilenir. Kullanıcıların uygulama güncellemesi yapmadan servis kesintisi yaşamaması için:

1. **Yeni sertifikayı 30 gün önce alın**
2. **Her iki fingerprint'i de listeye ekleyin** (eski + yeni)
3. **Sunucuda sertifikayı değiştirin**
4. **30 gün sonra eski fingerprint'i listeden çıkarın** (yeni uygulama versiyonu ile)

```dart
// Rotation örneği:
'api.ghostech.app': [
  'old_cert_expires_2025_06_01', // 30 gün sonra kaldırılacak
  'new_cert_expires_2026_06_01', // Aktif
],
```

### Development Ortamında Pinning'i Devre Dışı Bırakma

**local.properties** veya **--dart-define** ile:
```bash
flutter run --dart-define=GHOST_PINNING=false
```

`PinningPolicy.enforce` bu durumda `false` olur ve pinleme yapılmaz.

**⚠️ UYARI:** Production build'de asla `GHOST_PINNING=false` kullanmayın!

---

## 3. Ek Güvenlik İyileştirmeleri

### 3.1 Network Security Config (Android)

`android/app/src/main/res/xml/network_security_config.xml` dosyası oluşturun:

```xml
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
  <!-- Cleartext (HTTP) trafiği engelle -->
  <base-config cleartextTrafficPermitted="false">
    <trust-anchors>
      <certificates src="system" />
    </trust-anchors>
  </base-config>
  
  <!-- Debug build'de localhost'a izin ver -->
  <debug-overrides>
    <domain-config cleartextTrafficPermitted="true">
      <domain includeSubdomains="true">localhost</domain>
      <domain includeSubdomains="true">10.0.2.2</domain>
    </domain-config>
  </debug-overrides>
</network-security-config>
```

`android/app/src/main/AndroidManifest.xml` içinde referans verin:
```xml
<application
    android:networkSecurityConfig="@xml/network_security_config"
    ...>
```

### 3.2 App Transport Security (iOS)

iOS varsayılan olarak HTTPS zorunlu kılar. **Eğer HTTP'ye izin vermeniz gerekiyorsa** (önerilmez):

`ios/Runner/Info.plist` içinde:
```xml
<key>NSAppTransportSecurity</key>
<dict>
  <key>NSAllowsArbitraryLoads</key>
  <false/>
  <!-- Sadece localhost için HTTP'ye izin ver (debug) -->
  <key>NSExceptionDomains</key>
  <dict>
    <key>localhost</key>
    <dict>
      <key>NSExceptionAllowsInsecureHTTPLoads</key>
      <true/>
    </dict>
  </dict>
</dict>
```

### 3.3 ProGuard / R8 Code Shrinking (Android)

`android/app/build.gradle` içinde:
```gradle
android {
    buildTypes {
        release {
            // Code shrinking + obfuscation
            minifyEnabled true
            shrinkResources true
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
        }
    }
}
```

`android/app/proguard-rules.pro` dosyası oluşturun:
```proguard
# Flutter wrapper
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

# Cryptography
-keep class org.bouncycastle.** { *; }
-dontwarn org.bouncycastle.**
```

---

## 4. Güvenlik Test Checklist

Release öncesi şu testleri yapın:

- [ ] **SSL Pinning:** Burp Suite veya mitmproxy ile MITM denemesi yapın (başarısız olmalı)
- [ ] **Root Detection:** Root'lu/jailbreak'li cihazda test edin (algılanmalı)
- [ ] **Code Obfuscation:** APK'yı jadx veya apktool ile tersine mühendislik yapın (okunaksız olmalı)
- [ ] **E2EE:** Wireshark ile network trafiğini inceleyin (mesaj içeriği görünmemeli)
- [ ] **Secure Storage:** Cihaz backup'ından veya root shell'den key dosyalarına erişim deneyin (şifreli olmalı)
- [ ] **Runtime Integrity:** Frida ile runtime hooking deneyin (algılanmalı, freeRASP kullanıyorsanız)

---

## 5. İletişim ve Destek

Güvenlik açığı keşfederseniz: `security@ghostech.app`

**Responsible Disclosure:** Lütfen açığı public etmeden önce bize bildirin, 90 gün içinde yanıt vereceğiz.

---

**Son Güncelleme:** 2025-01-XX
**Versiyon:** 1.0.0
