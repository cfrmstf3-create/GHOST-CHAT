# Ghost Chat İyzico Backend (Ücretsiz)

Render.com üzerinde çalışan ücretsiz backend servisi.

## 🚀 Render.com'a Deploy

1. **GitHub'a Yükle**
   ```bash
   cd iyzico-backend
   git init
   git add .
   git commit -m "Ghost Chat İyzico Backend"
   git remote add origin https://github.com/KULLANICI_ADIN/ghost-chat-backend.git
   git push -u origin main
   ```

2. **Render.com'a Gir**
   - https://render.com → Sign Up (GitHub ile giriş yap)
   - "New +" → "Web Service"
   - GitHub reposunu seç: `ghost-chat-backend`

3. **Ayarlar**
   - **Name:** `ghost-chat-backend` (veya istediğin isim)
   - **Environment:** `Node`
   - **Build Command:** `npm install`
   - **Start Command:** `npm start`
   - **Plan:** `Free` (0$/ay)

4. **Environment Variables Ekle**
   ```
   IYZICO_API_KEY=sandbox-XNfEvWovi11qwVH0gzFRovLp995ywSjO
   IYZICO_SECRET_KEY=sandbox-s4b6LQrAxydo5LHza2T8zQ3vHzzdhWUw
   IYZICO_URI=https://sandbox-api.iyzipay.com
   BASE_URL=https://ghost-chat-backend.onrender.com
   FIREBASE_SERVICE_ACCOUNT={"type":"service_account",...}
   ```

5. **Deploy Et**
   - "Create Web Service" → 5-10 dakika bekle
   - URL: `https://ghost-chat-backend.onrender.com`

## 🔑 Firebase Service Account

Firebase Console → Project Settings → Service Accounts → "Generate New Private Key"

İndirilen JSON dosyasını **tek satıra** dönüştür:
```bash
cat serviceAccountKey.json | jq -c
```

Çıktıyı kopyala ve Render'da `FIREBASE_SERVICE_ACCOUNT` değişkenine yapıştır.

## 📱 Flutter'ı Güncelle

`lib/core/services/payment_service.dart` dosyasındaki URL'yi değiştir:

```dart
final baseUrl = 'https://ghost-chat-backend.onrender.com';
```

## ✅ Test Et

Deploy sonrası tarayıcıda aç:
- https://ghost-chat-backend.onrender.com

Şunu görmeli: `{"status":"ok","message":"Ghost Chat İyzico Backend"}`

## ⚠️ Önemli Notlar

- **Ücretsiz planda** 15 dakika inaktiften sonra uyur (ilk istek 30sn sürer)
- Ayda 750 saat ücretsiz (yeterli)
- Production'a geçince `IYZICO_URI` değiştir: `https://api.iyzipay.com`
