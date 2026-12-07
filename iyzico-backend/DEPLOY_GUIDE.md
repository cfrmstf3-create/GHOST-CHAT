# 🚀 Render.com'a Deploy Rehberi

## Adım 1: Firebase Service Account Al

1. Firebase Console'a git: https://console.firebase.google.com
2. Projeyi seç: **ghost-chat-ae9f9**
3. ⚙️ Project Settings → **Service Accounts** sekmesi
4. **Generate New Private Key** → Dosya indirilecek (`ghost-chat-ae9f9-xxxxx.json`)

## Adım 2: Service Account JSON'ı Tek Satıra Dönüştür

Terminal'de:
```bash
cd ~/İndirilenler
cat ghost-chat-ae9f9-*.json | tr -d '\n' > firebase-single-line.txt
```

Veya online: https://jsonformatter.org/json-minify

Çıktıyı kopyala (başta `{` bitişte `}` olmalı).

## Adım 3: GitHub Repo Oluştur

```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/iyzico-backend

# Git repo başlat
git init
git add .
git commit -m "Ghost Chat İyzico Backend"

# GitHub'a yükle (önce GitHub'da repo oluştur)
git remote add origin https://github.com/KULLANICI_ADIN/ghost-chat-backend.git
git branch -M main
git push -u origin main
```

## Adım 4: Render.com'a Deploy

1. **Render.com'a Git**: https://render.com
2. **Sign Up** → GitHub ile giriş yap
3. **Dashboard** → "New +" → **Web Service**
4. **Connect Repository** → `ghost-chat-backend` seç
5. **Ayarları Yap:**
   - **Name:** `ghost-chat-backend` (veya istediğin isim)
   - **Environment:** `Node`
   - **Build Command:** `npm install`
   - **Start Command:** `npm start`
   - **Instance Type:** `Free` ✅

6. **Environment Variables Ekle** (Add Environment Variable):

```
IYZICO_API_KEY
sandbox-XNfEvWovi11qwVH0gzFRovLp995ywSjO

IYZICO_SECRET_KEY
sandbox-s4b6LQrAxydo5LHza2T8zQ3vHzzdhWUw

IYZICO_URI
https://sandbox-api.iyzipay.com

BASE_URL
https://ghost-chat-backend.onrender.com

FIREBASE_SERVICE_ACCOUNT
{"type":"service_account","project_id":"ghost-chat-ae9f9",...}
```

**⚠️ FIREBASE_SERVICE_ACCOUNT:** Adım 2'de aldığın tek satırlık JSON'ı buraya yapıştır!

7. **Create Web Service** → Deploy başlayacak (5-10 dakika)

## Adım 5: Backend URL'yi Güncelle

Deploy bitince Render şöyle bir URL verecek:
```
https://ghost-chat-backend.onrender.com
```

(İsim verdiysen farklı olabilir)

Flutter kodunda güncelle:

**`lib/core/services/payment_service.dart`** dosyasını aç:

```dart
// 13. satır:
static const String _baseUrl = 'https://ghost-chat-backend.onrender.com';
```

Eğer Render farklı URL verdiyse buraya yaz.

## Adım 6: Test Et

Tarayıcıda aç:
```
https://ghost-chat-backend.onrender.com
```

Şunu görmeli:
```json
{
  "status": "ok",
  "message": "Ghost Chat İyzico Backend",
  "timestamp": "2026-10-13T..."
}
```

## Adım 7: Uygulamayı Derle ve Test Et

```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat
flutter pub get
flutter build linux --release
```

APK için:
```bash
flutter build apk --release
```

Test kartıyla dene:
- **Kart:** 5528 7900 0000 0008
- **CVV:** 123
- **Son Kullanma:** 12/30
- **İsim:** Test User

## ⚠️ Önemli Notlar

### Render.com Ücretsiz Plan Limitleri:
- ✅ 750 saat/ay (31 günlük ayda = 744 saat, yeterli!)
- ⚠️ 15 dakika inaktiften sonra uyur
- ⏱️ İlk istek 30-60 saniye sürebilir (cold start)

### Production'a Geçiş (Gerçek Para):
1. İyzico production hesabı aç: https://merchant.iyzipay.com
2. API anahtarlarını al (production)
3. Render Environment Variables güncelle:
   - `IYZICO_API_KEY` → production key
   - `IYZICO_SECRET_KEY` → production secret
   - `IYZICO_URI` → `https://api.iyzipay.com`
4. Restart service

### İyzico Webhook:
Render deploy sonrası İyzico Dashboard'a ekle:
```
https://ghost-chat-backend.onrender.com/payment-callback
```

## 🐛 Sorun Giderme

### "Bu siteye ulaşılamıyor" Hatası:
- Render deploy tamamlanmış mı? (Dashboard'da "Live" yazmalı)
- Environment variables doğru mu?
- Backend URL'si Flutter kodunda güncel mi?

### "Firebase error: Permission denied":
- Service Account JSON doğru mu?
- Firestore Rules güncel mi?

### Ödeme başarılı ama badge gelmiyor:
- Render Logs kontrol et: Dashboard → Service → Logs
- Firebase Console → Firestore → `payments` collection'ını kontrol et

---

## 📞 Yardım

Herhangi bir sorun olursa Render Logs'a bak:
```
Render Dashboard → ghost-chat-backend → Logs
```

Tüm hatalar orada görünür.
