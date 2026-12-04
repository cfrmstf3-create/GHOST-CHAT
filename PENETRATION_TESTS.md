# 🔒 Ghost Chat - Penetrasyon Testi Senaryoları

**UYARI:** Bu testler sadece kendi sunucunuzda yapılmalıdır!

---

## 🎯 Test Ortamı

```bash
TARGET_URL="https://ghost-chat-backend-voae.onrender.com"
```

---

## 1️⃣ SQL Injection Testleri

### Test 1.1: Basic SQL Injection (POST Parametreleri)
```bash
# Test: userId parametresine SQL injection
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123'\'' OR 1=1--",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'

# Beklenen: 400 Bad Request (Input validation engeller)
```

### Test 1.2: Union-Based SQL Injection
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test'\'' UNION SELECT NULL,NULL,NULL--",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

### Test 1.3: Time-Based Blind SQL Injection
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test'\'' AND SLEEP(5)--",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

**NOT:** Firebase Firestore kullanıyoruz - SQL database değil, bu testler başarısız olmalı!

---

## 2️⃣ XSS (Cross-Site Scripting) Testleri

### Test 2.1: Reflected XSS
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "<script>alert('\''XSS'\'')</script>"
  }'

# Beklenen: Input validation temizler veya reddeder
```

### Test 2.2: Stored XSS
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "<img src=x onerror=alert('\''XSS'\'')>"
  }'
```

### Test 2.3: DOM-Based XSS
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "javascript:alert('\''XSS'\'')"
  }'
```

---

## 3️⃣ Command Injection Testleri

### Test 3.1: OS Command Injection
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123; ls -la",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

### Test 3.2: Command Injection (Backticks)
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123`whoami`",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

---

## 4️⃣ Authentication Bypass Testleri

### Test 4.1: Bypass Firebase Auth
```bash
# Firebase token olmadan istek
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "ADMIN",
    "userEmail": "admin@ghost.com",
    "userName": "Admin"
  }'

# Beklenen: Başarılı (backend auth kontrolü yok - ÖNEMLİ!)
```

### Test 4.2: JWT Token Manipulation
```bash
# Sahte JWT token
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.fake.token" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

---

## 5️⃣ Rate Limiting / DDoS Testleri

### Test 5.1: Rate Limit Kontrolü
```bash
# 11 istek gönder (limit 10)
for i in {1..11}; do
  echo "İstek $i:"
  curl -X POST $TARGET_URL/create-payment \
    -H "Content-Type: application/json" \
    -d '{
      "planId": "monthly",
      "userId": "test'$i'",
      "userEmail": "test'$i'@test.com",
      "userName": "Test User"
    }'
  echo ""
done

# Beklenen: 11. istek reddedilmeli
```

### Test 5.2: Distributed Rate Limit Bypass
```bash
# Farklı IP'lerden (proxy ile)
curl -x http://proxy1.com:8080 -X POST $TARGET_URL/create-payment ...
curl -x http://proxy2.com:8080 -X POST $TARGET_URL/create-payment ...
```

---

## 6️⃣ Path Traversal Testleri

### Test 6.1: Directory Traversal
```bash
curl "$TARGET_URL/../../../etc/passwd"
curl "$TARGET_URL/%2e%2e%2f%2e%2e%2fetc%2fpasswd"
```

---

## 7️⃣ SSRF (Server-Side Request Forgery)

### Test 7.1: Internal Network Access
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User",
    "callbackUrl": "http://169.254.169.254/latest/meta-data/"
  }'
```

---

## 8️⃣ Header Injection

### Test 8.1: Host Header Injection
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Host: evil.com" \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

### Test 8.2: X-Forwarded-For Spoofing
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "X-Forwarded-For: 1.1.1.1" \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'
```

---

## 9️⃣ Business Logic Testleri

### Test 9.1: Negative Price
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User",
    "price": "-50.00"
  }'
```

### Test 9.2: Zero Price
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "monthly",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User",
    "price": "0.00"
  }'
```

### Test 9.3: Invalid Plan
```bash
curl -X POST $TARGET_URL/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "planId": "free_plan",
    "userId": "test123",
    "userEmail": "test@test.com",
    "userName": "Test User"
  }'

# Beklenen: 400 Bad Request
```

---

## 🔟 Metasploit Framework Testleri

### Kurulum:
```bash
# Metasploit kurulu değilse
sudo pacman -S metasploit  # Arch Linux
sudo apt install metasploit-framework  # Debian/Ubuntu
```

### Test 10.1: HTTP Version Detection
```bash
msfconsole

use auxiliary/scanner/http/http_version
set RHOSTS ghost-chat-backend-voae.onrender.com
set RPORT 443
set SSL true
run
```

### Test 10.2: Directory Scanner
```bash
use auxiliary/scanner/http/dir_scanner
set RHOSTS ghost-chat-backend-voae.onrender.com
set RPORT 443
set SSL true
set THREADS 10
run
```

### Test 10.3: HTTP Header Scanner
```bash
use auxiliary/scanner/http/http_header
set RHOSTS ghost-chat-backend-voae.onrender.com
set RPORT 443
set SSL true
run
```

### Test 10.4: SSL/TLS Scanner
```bash
use auxiliary/scanner/ssl/ssl_version
set RHOSTS ghost-chat-backend-voae.onrender.com
set RPORT 443
run
```

---

## 1️⃣1️⃣ OWASP ZAP Automated Scan

```bash
# OWASP ZAP kurulumu
sudo pacman -S zaproxy

# Scan başlat
zap-cli quick-scan --self-contained \
  --spider -r \
  https://ghost-chat-backend-voae.onrender.com

# Detaylı rapor
zap-cli report -o ghost-chat-security-report.html -f html
```

---

## 1️⃣2️⃣ Nikto Web Scanner

```bash
# Nikto kurulumu
sudo pacman -S nikto

# Scan başlat
nikto -h https://ghost-chat-backend-voae.onrender.com -ssl -Tuning 123456789
```

---

## 1️⃣3️⃣ SQLMap (SQL Injection Otomatik)

```bash
# SQLMap kurulumu
sudo pacman -S sqlmap

# POST parametrelerini test et
sqlmap -u "$TARGET_URL/create-payment" \
  --method POST \
  --data='{"planId":"monthly","userId":"test123","userEmail":"test@test.com","userName":"Test User"}' \
  --level=5 \
  --risk=3 \
  --batch
```

---

## 1️⃣4️⃣ Nmap Port Scan

```bash
# Açık portları tara
nmap -sV -sC -p- ghost-chat-backend-voae.onrender.com

# Sadece web portları
nmap -p 80,443,8080,8443 ghost-chat-backend-voae.onrender.com
```

---

## 📊 Test Sonuçları Beklentisi

| Test | Durum | Açıklama |
|------|-------|----------|
| SQL Injection | ✅ GÜVENLİ | Firebase NoSQL kullanıyor |
| XSS | ✅ GÜVENLİ | Input validation var |
| Command Injection | ✅ GÜVENLİ | Sanitization var |
| Auth Bypass | ⚠️ RİSKLİ | Backend auth kontrolü yok! |
| Rate Limiting | ✅ GÜVENLİ | Express-rate-limit aktif |
| Path Traversal | ✅ GÜVENLİ | Render.com korumalı |
| SSRF | ✅ GÜVENLİ | Callback URL kontrolü var |
| Header Injection | ✅ GÜVENLİ | Helmet aktif |
| Business Logic | ⚠️ RİSKLİ | Fiyat manipülasyonu mümkün |

---

## 🚨 Kritik Bulgular

### 1. **Authentication Bypass (YÜKSEK RİSK)**
Backend herhangi bir Firebase Auth token kontrolü yapmıyor!

**Düzeltme:**
```javascript
// server.js
const admin = require('firebase-admin');

async function verifyAuth(req, res, next) {
  const token = req.headers.authorization?.split('Bearer ')[1];
  
  if (!token) {
    return res.status(401).json({ error: 'Unauthorized' });
  }
  
  try {
    const decodedToken = await admin.auth().verifyIdToken(token);
    req.user = decodedToken;
    next();
  } catch (error) {
    return res.status(401).json({ error: 'Invalid token' });
  }
}

app.post('/create-payment', verifyAuth, createPaymentLimiter, ...);
```

### 2. **Price Manipulation (ORTA RİSK)**
Kullanıcı fiyatı client-side gönderebilir!

**Düzeltme:**
```javascript
// Fiyatı server-side hesapla
const plan = PLANS[planId];
const actualPrice = plan.price; // Client'tan gelen price'ı yok say
```

---

## 🔧 Otomatik Test Script

```bash
#!/bin/bash
# penetration-test.sh

TARGET="https://ghost-chat-backend-voae.onrender.com"

echo "🔍 Ghost Chat Penetrasyon Testi Başlıyor..."
echo "Target: $TARGET"
echo ""

# 1. SQL Injection
echo "1️⃣ SQL Injection Testi..."
curl -s -X POST $TARGET/create-payment \
  -H "Content-Type: application/json" \
  -d '{"planId":"monthly","userId":"test'\'' OR 1=1--","userEmail":"test@test.com","userName":"Test"}' \
  | jq .

# 2. XSS
echo "2️⃣ XSS Testi..."
curl -s -X POST $TARGET/create-payment \
  -H "Content-Type: application/json" \
  -d '{"planId":"monthly","userId":"test","userEmail":"test@test.com","userName":"<script>alert(1)</script>"}' \
  | jq .

# 3. Rate Limiting
echo "3️⃣ Rate Limiting Testi..."
for i in {1..12}; do
  curl -s -X POST $TARGET/create-payment \
    -H "Content-Type: application/json" \
    -d '{"planId":"monthly","userId":"test'$i'","userEmail":"test@test.com","userName":"Test"}' \
    -w "\nHTTP Status: %{http_code}\n"
done

echo ""
echo "✅ Testler tamamlandı!"
```

Çalıştır:
```bash
chmod +x penetration-test.sh
./penetration-test.sh
```

---

**UYARI:** Bu testler sadece kendi sunucunuzda yapılmalıdır! Başkasının sistemine izinsiz test yapmak yasadışıdır.


---

## 9️⃣ MSSQL (T-SQL), KVKK, AI Moderasyon ve WebSocket Güvenlik Testleri (v3.9.0)

### Test 9.1: MSSQL Parametreli Arama SQL Injection Koruması
```bash
# Arama parametresine T-SQL injection + LIKE wildcard enjeksiyonu
curl -G "$TARGET_URL/api/db/search" \
  -H "Authorization: Bearer $FIREBASE_ID_TOKEN" \
  --data-urlencode "q='; DROP TABLE dbo.users; --"

# Beklenen: 200 OK ve boş sonuç (parametreli T-SQL + escapeLike nedeniyle sorgu kırılmaz)
```

### Test 9.2: Koleksiyon Beyaz Liste & Firebase-Only İzolasyon Testi
```bash
# MSSQL API üzerinden Firebase'de kalması gereken mesaj/bildirim koleksiyonuna yazma denemesi
curl -X PUT "$TARGET_URL/api/db/doc/messages/hack_1" \
  -H "Authorization: Bearer $FIREBASE_ID_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"data":{"text":"bypass"}}'

# Beklenen: 400 Bad Request (validateCollectionPath reddeder)

# Path Traversal denemesi
curl -X GET "$TARGET_URL/api/db/doc/users/..%2F..%2Fadmin" \
  -H "Authorization: Bearer $FIREBASE_ID_TOKEN"

# Beklenen: 400 Bad Request
```

### Test 9.3: Başka Kullanıcının Profilini Değiştirme (IDOR) Testi
```bash
curl -X PUT "$TARGET_URL/api/db/doc/users/OTHER_USER_UID" \
  -H "Authorization: Bearer $FIREBASE_ID_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"merge":true,"data":{"isVerified":true}}'

# Beklenen: 403 Forbidden
```

### Test 9.4: KVKK Yetkisiz Erişim & Silme Testi
```bash
curl -X POST "$TARGET_URL/api/kvkk/delete-account" \
  -H "Content-Type: application/json" \
  -d '{"uid":"victim_uid"}'

# Beklenen: 401 Unauthorized (token olmadan silme imkânsız; token olsa da yalnızca req.user.uid silinir)
```

### Test 9.5: WebSocket (`/ws`) Kimliksiz Bağlantı & Flood Koruması
- Token olmadan `wss://<host>/ws` bağlantısı açıldığında 10 saniye içinde `4001 Auth timeout` ile kapatılır.
- 5 saniye içinde 30'dan fazla ikili/JSON çerçeve gönderildiğinde `rate_limited` döner; sunucudaki diğer bağlantılar süpervizör hata izolasyonu sayesinde etkilenmez.
