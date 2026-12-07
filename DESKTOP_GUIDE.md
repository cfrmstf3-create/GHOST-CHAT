# 👻 GHOST CHAT - Linux & Windows GUI Masaüstü Uygulaması

Bu proje, hem **Linux** (X11 / Wayland) hem de **Windows** işletim sistemlerinde yüksek performansla çalışabilen, modern karanlık/neon temalı çapraz platform masaüstü sosyal medya ve anlık mesajlaşma uygulamasıdır.

---

## 🚀 Hızlı Başlangıç

### 🐧 Linux'ta Çalıştırma:

Proje dizininde tek bir komutla derlenmiş release sürümünü çalıştırabilirsiniz:

```bash
./run_linux.sh
```

Veya doğrudan derlenmiş binary dosyasını açabilirsiniz:
```bash
cd ghost_chat
./build/linux/x64/release/bundle/ghost_chat
```

Yeni bir derleme yapmak için:
```bash
cd ghost_chat
flutter build linux --release
```

---

### 🪟 Windows'ta Kurulum ve Çalıştırma:

Windows üzerinde kullanıcıların herhangi bir komut satırı veya `.bat` dosyasıyla uğraşmasına gerek yoktur; doğrudan tek tıkla kurulan **Kurulum Sihirbazı EXE**'si (`GhostChat_Setup_x64.exe`) kullanılır:

1. **Doğrudan Kurulum (Son Kullanıcı):**
   - Dağıtım klasöründeki `dist\GhostChat_Setup_x64.exe` dosyasına çift tıklayın.
   - Kurulum sihirbazı otomatik olarak:
     - Masaüstü kısayolu (GHOSTECH logosuyla) oluşturur.
     - Başlat menüsüne GHOST CHAT programını ekler.
     - Windows Program Ekle/Kaldır sistemine kaydeder.
     - Kurulum sonunda uygulamayı anında başlatır.

2. **Geliştirici Olarak Setup EXE Paketini Üretmek:**
   - PowerShell üzerinden tek komutla Release derlemesi ve Inno Setup kurulum EXE'si oluşturabilirsiniz:
   ```powershell
   cd ghost_chat
   powershell -ExecutionPolicy Bypass -File windows\installer\build_installer.ps1
   ```
   *Oluşan Kurulum EXE'si: `ghost_chat\dist\GhostChat_Setup_x64.exe`*

3. **Manuel Derleme ve Inno Setup:**
   - Flutter Windows Release derlemesi:
     ```cmd
     cd ghost_chat
     flutter build windows --release
     ```
   - Ardından `ghost_chat\windows\installer\GhostChat_Setup.iss` dosyasına sağ tıklayıp **Compile** seçerek `GhostChat_Setup_x64.exe` dosyasını saniyeler içinde üretebilirsiniz.

---

## ✨ Masaüstü GUI Özellikleri

1. **Duyarlı (Responsive) Masaüstü Düzeni:**
   - Geniş ekranlarda (>= 750px) sol tarafta Discord & Telegram tarzı modern **Navigation Rail / Sidebar**.
   - Küçük pencerelerde otomatik olarak mobil/kompakt alt gezinme çubuğuna dönüşüm.
   
2. **Çok Pencereli Canlı Sohbet (Split-View Chat):**
   - Sol sütunda arama yapılabilir kullanıcı ve aktif arkadaş listesi (Online/Offline göstergeleri).
   - Sağ sütunda anlık mesajlaşma penceresi, neon konuşma balonları, zaman damgası ve durum rozetleri.
   - **Canlı Yazıyor Göstergesi:** 3 noktalı animasyonlu "yazıyor..." göstergesi.
   - **Masaüstü Kısayolu:** Mesaj yazarken `Enter` tuşuna basıldığında mesaj anında gönderilir, `Shift + Enter` yeni satır ekler.

3. **Sosyal Akış & Gönderi Paylaşımı (Feed):**
   - Üst tarafta aktif hayalet hikayeleri şeridi.
   - Hızlı gönderi oluşturucu (metin girişi, etiket seçimi ve anında akışa ekleme).
   - Beğeni (kalp animasyonu ve sayaç), yorum ekleme ve paylaşma butonları.

4. **Keşfet & Arama (Search):**
   - Kullanıcı adı, etiket veya konu bazlı anlık filtreleme.
   - Trend etiketler (#linux, #windows, #flutter, #cyberpunk).
   - Önerilen kullanıcı kartları ve doğrudan mesaj başlatma.

5. **Bildirim Merkezi:**
   - Mesaj, beğeni ve sistem duyurusu kartları.
   - Okunmamış sayaç rozetleri ve "Tümünü Okundu İşaretle" seçeneği.

6. **Profil & Gizlilik (Ghost Stealth Mode):**
   - Profil afişi, biyografi düzenleme, gönderi ve takipçi istatistikleri.
   - **Hayalet Modu:** Çevrimdışı görünerek görünmezlik sağlama.
   - **Masaüstü Bildirimleri** ve çoklu neon tema desteği (Mor Neon, Siber Mavi, Matrix Zümrüt).

7. **Sıfır Kesinti & Esnek Bağlantı:**
   - Hem Firebase arka planıyla çalışır hem de internet veya Firebase yapılandırması olmadığında **"Hızlı Giriş / Masaüstü Modu"** ile sıfır konfigürasyonla anında tam işlevsel olarak açılır.
