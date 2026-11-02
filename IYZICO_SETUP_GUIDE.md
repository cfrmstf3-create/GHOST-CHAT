# 💳 İyzico Ödeme Sistemi Kurulum Rehberi

## 🎯 Genel Bakış

Ghost Chat artık İyzico ödeme sistemini destekliyor! Kullanıcılar:
- ✅ Aylık Supporter (50₺/ay)
- ✅ Yıllık Supporter (300₺/yıl) 
- ✅ Tek Seferlik Bağış (100₺+)

yapabilir ve otomatik olarak **Supporter Badge** alabilir.

---

## 📋 Gereksinimler

### 1. İyzico Hesabı
- İyzico Merchant hesabı (https://merchant.iyzipay.com)
- API Key ve Secret Key

### 2. Firebase CLI
```bash
npm install -g firebase-tools
firebase login
```

### 3. Node.js
- Node.js 18+ gerekli

---

## 🚀 Kurulum Adımları

### Adım 1: İyzico Hesabı Oluştur

1. **İyzico'ya kaydol:**
   - Test için: https://sandbox-merchant.iyzipay.com/auth/register
   - Production: https://merchant.iyzipay.com/auth/register

2. **API Keyleri Al:**
   - Dashboard → Ayarlar → API Anahtarlarım
   - **API Key** kopyala
   - **Secret Key** kopyala

3. **Webhook URL Ekle:**
   - Dashboard → Ayarlar → Webhook
   - URL: `https://us-central1-[PROJECT_ID].cloudfunctions.net/iyzicoWebhook`
   - [PROJECT_ID] yerine Firebase project ID'nizi yazın

---

### Adım 2: Firebase Functions Kurulumu

```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat/functions

# Bağımlılıkları yükle
npm install

# TypeScript derle
npm run build
```

---

### Adım 3: İyzico API Keys Yapılandırması

**Test Ortamı (Sandbox):**
```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat

firebase functions:config:set iyzico.api_key="sandbox-YOUR_API_KEY"
firebase functions:config:set iyzico.secret_key="sandbox-YOUR_SECRET_KEY"
```

**Production Ortamı:**
```bash
firebase functions:config:set iyzico.api_key="YOUR_PRODUCTION_API_KEY"
firebase functions:config:set iyzico.secret_key="YOUR_PRODUCTION_SECRET_KEY"
```

**Config'i Kontrol Et:**
```bash
firebase functions:config:get
```

Çıktı şöyle olmalı:
```json
{
  "iyzico": {
    "api_key": "sandbox-...",
    "secret_key": "sandbox-..."
  }
}
```

---

### Adım 4: Functions Deploy

```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat

# Functions'ı deploy et
firebase deploy --only functions
```

Deploy başarılı olursa şu endpoint'ler oluşur:
- `createIyzicoPayment` - Ödeme isteği oluştur
- `iyzicoWebhook` - Ödeme bildirimi al
- `checkSupporterStatus` - Supporter durumu kontrol et

---

### Adım 5: Flutter Bağımlılıkları

pubspec.yaml'da cloud_functions ekli olmalı:
```yaml
dependencies:
  cloud_functions: ^4.5.0
```

Eğer yoksa ekle ve:
```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat
flutter pub get
```

---

## 🧪 Test Etme

### Test Kartları (Sandbox)

İyzico sandbox ortamında test için bu kartları kullan:

**✅ Başarılı Ödeme:**
```
Kart No: 5528 7900 0000 0008 (MasterCard)
CVV: 123
Son Kullanma: 12/30
Kart Sahibi: Test User
```

```
Kart No: 4766 6200 0000 0001 (Visa)
CVV: 123
Son Kullanma: 12/30
Kart Sahibi: Test User
```

**❌ Başarısız Ödeme:**
```
Kart No: 4111 1111 1111 1129
CVV: 123
Son Kullanma: 12/30
```

**🔒 3D Secure Test:**
```
Kart No: 5890 0400 0000 0016 (MasterCard)
CVV: 123
Son Kullanma: 12/30
```

### Test Adımları

1. **Uygulamayı Çalıştır:**
```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat
flutter run -d linux
```

2. **Bağış Sayfasına Git:**
   - Ana menü → Ayarlar → "Destekle" butonu
   - Veya profil → Rozet kısmı

3. **Plan Seç:**
   - Aylık/Yıllık/Tek Seferlik seçeneklerinden birini seç

4. **Ödemeye Geç:**
   - "Ödemeye Geç" butonuna bas
   - İyzico checkout sayfası tarayıcıda açılır

5. **Test Kartı ile Öde:**
   - Yukarıdaki test kartlarından birini kullan
   - Ödeme tamamla

6. **Badge Kontrolü:**
   - Uygulama otomatik yenilenecek
   - Profilinde Supporter badge görünecek

---

## 🔍 Hata Ayıklama

### Functions Loglarını İzle

```bash
firebase functions:log --only createIyzicoPayment,iyzicoWebhook
```

### Yaygın Hatalar

**1. "API Key geçersiz"**
- Config'i kontrol et: `firebase functions:config:get`
- Doğru API key'i kopyaladığından emin ol
- Sandbox/Production karışıklığı olabilir

**2. "Ödeme sayfası açılamadı"**
- Functions deploy edilmiş mi kontrol et
- Firebase project ID doğru mu?
- İnternet bağlantısı var mı?

**3. "Webhook çalışmıyor"**
- İyzico dashboard'da webhook URL'i doğru mu?
- Functions loglarını kontrol et
- Token doğru gönderilmiş mi?

**4. "Badge verilmedi"**
- Firestore'da `/payments` collection'ını kontrol et
- Ödeme `success` durumunda mı?
- Kullanıcı dokümanında `badge` array'i var mı?

### Debug Komutları

```bash
# Firestore'da ödemeleri kontrol et
firebase firestore:get payments

# Kullanıcı badge'ini kontrol et
firebase firestore:get users/[USER_ID]

# Functions'ı lokal test et
cd functions
npm run serve
```

---

## 🌍 Production'a Geçiş

### 1. İyzico Production API Keys Al

İyzico dashboard'da production API keys'leri al:
- Production API Key
- Production Secret Key

### 2. Config Güncelle

```bash
firebase functions:config:set iyzico.api_key="PRODUCTION_API_KEY"
firebase functions:config:set iyzico.secret_key="PRODUCTION_SECRET_KEY"
```

### 3. Functions'da URI Değiştir

`functions/src/index.ts` dosyasında:
```typescript
uri: 'https://api.iyzipay.com', // Production
// uri: 'https://sandbox-api.iyzipay.com', // Test (kaldır)
```

### 4. Deploy

```bash
npm run build
firebase deploy --only functions
```

### 5. Webhook URL Güncelle

İyzico Production dashboard'da webhook URL'ini güncelle:
```
https://us-central1-[PROJECT_ID].cloudfunctions.net/iyzicoWebhook
```

---

## 💰 Komisyon ve Ücretler

### İyzico Komisyonları
- **Standart:** %2.99 + KDV
- **3D Secure:** %2.99 + KDV
- **Taksit:** Plan bazlı

### Örnek Hesaplama

**Aylık Supporter (50₺):**
- Komisyon: 50 × 0.0299 = 1.50₺
- KDV (Komisyon üzerinden %20): 1.50 × 0.20 = 0.30₺
- **Toplam Kesinti:** 1.80₺
- **Net Kazanç:** 48.20₺

**Yıllık Supporter (300₺):**
- Komisyon: 300 × 0.0299 = 8.97₺
- KDV: 8.97 × 0.20 = 1.79₺
- **Toplam Kesinti:** 10.76₺
- **Net Kazanç:** 289.24₺

---

## 📊 Raporlama

### Firestore'da Veri Yapısı

**Payments Collection:**
```json
{
  "userId": "ABC123",
  "planId": "yearly",
  "planName": "Yıllık Supporter",
  "price": "300.00",
  "token": "xyz-token-123",
  "conversationId": "ghost_ABC123_1234567890",
  "status": "success",
  "paymentId": "iyzico-payment-id",
  "createdAt": Timestamp,
  "completedAt": Timestamp
}
```

**Users Collection (Badge Eklendi):**
```json
{
  "badge": ["SUPPORTER"],
  "supporterSince": Timestamp,
  "supporterPlan": "yearly"
}
```

### Dashboard'dan Kontrol

İyzico Merchant Dashboard:
- Ödemeler → Başarılı İşlemler
- Raporlar → Ödeme Raporları
- İstatistikler

---

## 🔐 Güvenlik

### ✅ Yapılması Gerekenler

1. **API Keys Gizli Tut:**
   - Asla client-side'da kullanma
   - Sadece Firebase Functions'da
   - Git'e commit etme (.gitignore)

2. **Webhook Doğrulama:**
   - İyzico imzasını kontrol et
   - Sadece İyzico IP'lerinden kabul et

3. **Rate Limiting:**
   - Functions'a rate limit ekle
   - Abuse önleme

4. **Firestore Rules:**
   - `badge` field'i sadece backend'den yazılabilir
   - Kullanıcılar okuyabilir

### Firestore Security Rules

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId} {
      allow read: if true;
      allow update: if request.auth.uid == userId 
                    && !('badge' in request.resource.data.diff(resource.data));
      // Badge değişikliği sadece Functions'tan
    }
    
    match /payments/{paymentId} {
      allow read: if request.auth.uid == resource.data.userId;
      allow write: if false; // Sadece Functions yazabilir
    }
  }
}
```

---

## 🎉 Tamamlandı!

İyzico entegrasyonu hazır! Artık kullanıcılar:
- ✅ Güvenli ödeme yapabilir
- ✅ Otomatik supporter badge alabilir
- ✅ Türk kartları kullanabilir
- ✅ 3D Secure ile güvenli işlem yapabilir

**Soru/Sorun için:**
- İyzico Destek: https://dev.iyzipay.com
- Firebase Dokümantasyon: https://firebase.google.com/docs/functions

---

**Son Güncelleme:** $(date '+%d/%m/%Y')
