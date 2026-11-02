# 👻 Ghost Chat - Yerli Sosyal Medya Uygulaması

![Flutter](https://img.shields.io/badge/Flutter-3.5.0-02569B?logo=flutter)
![Firebase](https://img.shields.io/badge/Firebase-Latest-FFCA28?logo=firebase)
![İyzico](https://img.shields.io/badge/İyzico-Payment-FF6600)

**Ghost Chat**, Flutter ile geliştirilmiş, gerçek zamanlı mesajlaşma, sesli/görüntülü arama ve sosyal medya özellikleri içeren yerli bir uygulamadır.

## ✨ Özellikler

### 📱 Mesajlaşma
- Gerçek zamanlı mesajlaşma (Firebase Realtime Database)
- Metin, resim, dosya paylaşımı
- Emoji desteği
- Markdown desteği
- Okundu bilgisi

### 🎙️ Arama Özellikleri
- **Sesli arama** (WebRTC)
- **Görüntülü arama** (WebRTC)
- **Ekran paylaşımı** (Desktop)
- Yüksek kaliteli ses (Opus 40kbps, FEC, AEC, ANS)
- TURN/STUN sunucuları (şehirler arası arama)
- TCP fallback (zayıf ağlarda)

### 🏰 Sunucu Sistemi
- Discord benzeri sunucular
- Kanallar (metin, sesli, görüntülü)
- Roller ve yetkiler
- Moderasyon araçları

### 👤 Profil Özellikleri
- Özelleştirilebilir profiller
- Avatar sistemi
- Badge sistemi (Supporter, Admin, vb.)
- Bio ve durum mesajı

### 💎 Supporter Sistemi
- İyzico ödeme entegrasyonu
- 3 plan: Aylık (50₺), Yıllık (300₺), Tek Seferlik (100₺)
- Otomatik badge verme
- Sandbox test modu

### 🔐 Güvenlik
- Firebase Authentication
- Google Sign-In
- Güvenli mesaj şifreleme
- Firestore Security Rules

## 🏗️ Proje Yapısı

```
GHOST-CHAT-main/
├── ghost_chat/              # Flutter uygulaması
│   ├── lib/
│   │   ├── core/           # Çekirdek servisler
│   │   ├── features/       # Özellikler (home, chat, profile, vb.)
│   │   └── main.dart
│   ├── linux/              # Linux desktop build
│   ├── android/            # Android build
│   └── pubspec.yaml
│
├── iyzico-backend/         # Node.js ödeme backend'i
│   ├── server.js           # Express API
│   ├── package.json
│   ├── DEPLOY_GUIDE.md     # Render.com deploy rehberi
│   └── README.md
│
├── DESKTOP_GUIDE.md        # Desktop kurulum rehberi
└── README.md               # Bu dosya
```

## 🚀 Kurulum

### Gereksinimler
- Flutter SDK 3.5.0+
- Dart SDK 3.5.0+
- Firebase hesabı
- Node.js 18+ (backend için)

### Flutter Uygulaması

```bash
cd ghost_chat
flutter pub get
flutter run -d linux
```

### Backend (Render.com)

Backend deployment için: `iyzico-backend/DEPLOY_GUIDE.md`

## 🧪 Test Etme

### Test Kartları (Sandbox)
```
✅ Başarılı: 5528 7900 0000 0008
❌ Başarısız: 4111 1111 1111 1129
CVV: 123, Tarih: 12/30
```

### Test Kullanıcıları
- Firebase Authentication ile Google Sign-In

## 📦 Build

### Linux Desktop
```bash
cd ghost_chat
flutter build linux --release
```

### Android APK
```bash
flutter build apk --release
```

### Windows (Windows makinede)
```bash
flutter build windows --release
```

## 🔧 Yapılandırma

### Firebase Setup
1. Firebase Console → Yeni proje
2. Authentication → Google Sign-In aktif et
3. Firestore Database oluştur
4. `google-services.json` indir → `android/app/`
5. `firebase_options.dart` oluştur

### İyzico Setup
1. İyzico Sandbox hesabı aç
2. API anahtarlarını al
3. Backend'i deploy et (Render.com)
4. `payment_service.dart` → Backend URL'yi güncelle

## 🛠️ Teknolojiler

**Frontend:**
- Flutter 3.5.0
- Dart 3.5.0
- Firebase (Auth, Firestore, Storage, Realtime DB)
- WebRTC (flutter_webrtc)
- BLoC (State Management)

**Backend:**
- Node.js 18
- Express.js
- İyzico Payment Gateway
- Firebase Admin SDK
- Render.com (Hosting)

## 📄 Lisans

Bu proje özel kullanım içindir.

## 👨‍💻 Geliştirici

**Ghost Chat Team**
- Email: cfrmstf@gmail.com
- Firebase Project: ghost-chat-ae9f9

## 🐛 Bilinen Sorunlar

- [ ] İlk arama bağlantısı 5-10 saniye sürebilir (STUN/TURN negotiation)
- [ ] Render.com ücretsiz plan: 15 dakika inaktiften sonra uyur
- [ ] Desktop: Bazı Linux dağıtımlarında mikrofon izni manuel gerekebilir

## 📝 Changelog

### v1.0.0 (2026-10-13)
- ✅ İlk stabil sürüm
- ✅ WebRTC sesli/görüntülü arama
- ✅ İyzico ödeme entegrasyonu
- ✅ Supporter badge sistemi
- ✅ Desktop (Linux) desteği
- ✅ Modernize UI

## 🔜 Gelecek Özellikler

- [ ] iOS build
- [ ] Web build (PWA)
- [ ] Push notifications
- [ ] Grup aramaları (3+ kişi)
- [ ] Hikaye özelliği
- [ ] Gelişmiş moderasyon araçları
