# WebRTC Sesli/Görüntülü Arama Tanılama Rehberi

## 🎯 Özellikler

Ghost Chat uygulaması şu WebRTC özelliklerini içerir:

- ✅ Sesli arama (Voice Call)
- ✅ Görüntülü arama (Video Call)
- ✅ Ekran paylaşımı (Screen Share)
- ✅ Mikrofon mute/unmute
- ✅ Kamera açma/kapatma
- ✅ Çoklu sinyal kanalı (LAN UDP + MQTT + Firebase)
- ✅ STUN/TURN sunucuları (NAT aşımı için)
- ✅ ICE candidate yönetimi

## 🔍 Test Adımları

### 1. İzin Kontrolü

WebRTC'nin çalışması için mikrofon ve kamera izinleri gereklidir:

**Linux'ta İzin Verme:**
```bash
# Kullanıcı gruplarını kontrol et
groups $USER

# Gerekli grupları ekle
sudo usermod -a -G audio,video $USER

# Oturumu yeniden başlat (logout/login)
```

**Cihaz Kontrolü:**
```bash
# Mikrofon listesi
arecord -l

# Kamera listesi
v4l2-ctl --list-devices

# Kamera test
ffplay /dev/video0
```

### 2. İki Ayrı Kullanıcı ile Test

Sesli/görüntülü aramayı test etmek için **iki farklı hesap** gerekir:

**Seçenek 1: İki Ayrı Cihaz**
- Cihaz 1: Kullanıcı A ile giriş yap
- Cihaz 2: Kullanıcı B ile giriş yap
- Kullanıcı A, Kullanıcı B'yi ara

**Seçenek 2: Aynı Cihazda İki Pencere (Debug Amaçlı)**
```bash
cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat

# Terminal 1 - Kullanıcı 1
export PATH="$HOME/flutter/bin:$PATH"
flutter run -d linux

# Terminal 2 - Kullanıcı 2 (farklı mikrofon/kamera gerekir)
flutter run -d linux
```

### 3. Arama Başlatma

1. Ana ekranda sohbet listesinden bir kullanıcı seç
2. Sağ üstteki **📞 Sesli Arama** veya **📹 Görüntülü Arama** butonuna bas
3. Karşı tarafta gelen arama bildirimi görünmeli
4. "Kabul Et" butonuna bas
5. 1-3 saniye içinde bağlantı kurulmalı

### 4. Log Kontrolü

Debug loglarını terminal çıktısında kontrol et:

```
CallSignalingService: Başlatılıyor (UID: user123)
CallSignalingService: LAN UDP Broadcast dinleniyor (45454)
CallSignalingService: MQTT bağlantısı BAŞARILI!
WebRTC: Offer created and sent
WebRTC: ICE candidate generated: candidate:...
WebRTC: Answer alındı, setRemoteDescription yapılıyor...
WebRTC: Connection state: RTCPeerConnectionStateConnected
```

## 🐛 Yaygın Sorunlar ve Çözümleri

### Sorun 1: "Mikrofon/kamera izni verilmedi"

**Çözüm:**
```bash
# Sistem izinlerini kontrol et
ls -l /dev/video* /dev/snd/*

# İzinler yoksa:
sudo chmod a+rw /dev/video0
sudo chmod a+rw /dev/snd/*
```

### Sorun 2: "Karşı taraf bağlanmıyor"

**Olası Nedenler:**
- Firebase bağlantısı yok → Uygulamayı internete bağlı olarak başlat
- MQTT broker erişilemiyor → Log'da "MQTT bağlantısı BAŞARILI" mesajını kontrol et
- Sinyal race condition → Her iki tarafın da uygulamayı yeniden başlat

**Debug:**
```bash
# MQTT broker erişimini test et
nc -zv broker.emqx.io 1883
nc -zv broker.hivemq.com 1883
```

### Sorun 3: "Ses gidiyor ama gelmiyor / Ses gelmiyor"

**Çözüm:**
1. Hoparlör/Mikrofon ayarlarını kontrol et (uygulama içi ayarlar menüsü)
2. Sistem ses seviyesini kontrol et:
```bash
alsamixer
```
3. Remote stream'in düzgün geldiğini log'dan kontrol et:
```
WebRTC: onTrack called (kind: audio)
WebRTC: ICE connection state: RTCIceConnectionStateConnected
```

### Sorun 4: "Video donuyor / Görüntü yok"

**Çözüm:**
- Ağ bağlantısını kontrol et (zayıf ağda video kesilir)
- Kamera kullanımda mı kontrol et:
```bash
lsof | grep /dev/video0
```
- Video track'in etkin olduğunu kontrol et (log'da `onTrack called (kind: video)`)

### Sorun 5: "Ekran paylaşımı çöküyor"

**Durum:** ✅ **DÜZELTİLDİ** - Try-catch bloğu ve detaylı hata mesajları eklendi.

Eğer hala sorun varsa:
```bash
# Linux'ta ekran paylaşımı için PipeWire/XDG Desktop Portal gerekir
sudo apt install xdg-desktop-portal xdg-desktop-portal-gtk pipewire
```

### Sorun 6: "NAT/Firewall aşılamıyor"

**Çözüm:**
- TURN sunucuları zaten yapılandırılmış (openrelay.metered.ca)
- Eğer kurumsal ağdaysanız ve yine de bağlanamıyorsanız:
  - Port 1883 (MQTT) açık olmalı
  - STUN/TURN portları (80, 443, 3478) açık olmalı

## 📊 WebRTC İstatistikleri

Arama sırasında bağlantı kalitesini görmek için:

1. Debug loglarında ICE connection state'i takip et
2. Connection state `connected` olmalı
3. ICE candidates gelmeli (`caller_ice`, `answerer_ice`)

## 🔧 Gelişmiş Debug

### Firestore Console'dan Sinyal Kontrolü

Firebase Console'a git:
```
https://console.firebase.google.com/
→ Firestore Database
→ calls collection
→ İlgili callId dokümanı
```

Şunları kontrol et:
- `status`: "ringing" → "inCall" → "ended"
- `offer`: SDP offer objesi var mı?
- `answer`: SDP answer objesi var mı?
- `callerIceCandidates`: ICE candidate listesi var mı?
- `answererIceCandidates`: ICE candidate listesi var mı?

### MQTT Mesajlarını İzleme

```bash
# MQTT client yükle
sudo apt install mosquitto-clients

# Ghost Chat kanalını dinle (kendi UID'inle değiştir)
mosquitto_sub -h broker.emqx.io -t "ghostchat/users/YOUR_UID/calls" -v
```

## ✅ Başarı Kriterleri

Arama başarılı sayılır eğer:

1. ✅ Call başlatıldığında karşı tarafta bildirim gelir
2. ✅ Kabul edildiğinde her iki tarafta "Bağlanıyor..." mesajı görülür
3. ✅ 1-3 saniye içinde ses/video akışı başlar
4. ✅ Call timer (00:05, 00:06...) artmaya başlar
5. ✅ Mikrofon mute/unmute, kamera aç/kapat butonları çalışır
6. ✅ Call sonlandırıldığında her iki taraf da kapanır

## 🚀 Performans İyileştirmeleri

Uygulamada zaten mevcut optimizasyonlar:

1. **Çoklu Sinyal Kanalı**: LAN UDP + MQTT + Firebase (en hızlısı kazanır)
2. **ICE Candidate Önbellekleme**: Race condition önleme
3. **Adaptif Bitrate**: Ağ durumuna göre video kalitesi ayarlanır
4. **Graceful Disconnect**: 12 saniye yeniden bağlanma süresi
5. **Audio-only Fallback**: Kamera açılmazsa otomatik sesli aramaya geç

## 📞 Destek

Hala sorun yaşıyorsanız:

1. Terminal çıktısının tamamını kaydet
2. Firebase Console'dan call dokümanının screenshot'unu al
3. `flutter doctor -v` çıktısını al
4. Sistem bilgileri:
```bash
uname -a
flutter --version
pactl list sources short  # Mikrofon listesi
pactl list sinks short    # Hoparlör listesi
```

---

**Not:** Supporter badge sorunu ve ekran paylaşımı çökme sorunu çözüldü. WebRTC altyapısı tam ve çalışır durumda!
