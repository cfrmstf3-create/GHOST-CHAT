# GHOST CHAT — 6698 Sayılı KVKK Teknik ve İdari Uyumluluk Rehberi

**Sürüm:** 2026.1  
**Veri Sorumlusu:** GHOSTECH (Ghost Chat)  
**KVKK Başvuru Kanalı:** `kvkk@ghostchat.im` · Uygulama içi: `Ayarlar > Gizlilik ve Güvenlik > KVKK Aydınlatma, Açık Rıza ve Veri Hakları`

---

## 1. Kişisel Veri Envanteri ve Veri Minimizasyonu

| Veri Kategorisi | Veri Öğeleri | Amaç | Hukuki Sebep (KVKK m.5) | Saklama Yeri |
|---|---|---|---|---|
| **Kimlik & Hesap** | Kullanıcı adı, e-posta, UID, profil fotoğrafı, biyografi | Hesap açma ve uygulama hizmetinin sunulması | Sözleşmenin ifası (m.5/2-c) | Firebase Auth + MSSQL `dbo.users` |
| **İletişim** | E2EE şifreli DM'ler, sunucu kanal mesajları, bildirimler | Mesajlaşma ve anlık iletişim | Sözleşmenin ifası (m.5/2-c) | Firebase Firestore + Yerel cihaz (WhatsApp modunda sunucudan silinir) |
| **Ödeme / Market** | İyzico işlem token'ı, satın alınan dijital öğe kimliği (kart numarası **saklanmaz**) | Satın alma ve yasal mali yükümlülük | Hukuki yükümlülük & sözleşme (m.5/2-c, ç) | MSSQL `dbo.payments`, `dbo.user_inventory` |
| **Güvenlik & Oturum** | Aktif cihaz oturum ID'si, 2FA/TOTP durumu, moderasyon raporları | Hesap güvenliği, spam/dolandırıcılık önleme | Meşru menfaat (m.5/2-f) | MSSQL `dbo.reports`, `dbo.admin_audit_logs` |
| **Açık Rıza Kayıtları** | Aydınlatma sürümü, ayrı onay tercihleri, zaman damgası | Hukuki ispat ve rıza yönetimi | Açık Rıza (m.5/1) & Kanuni yükümlülük | MSSQL `dbo.kvkk_consents`, `dbo.kvkk_requests` |

---

## 2. Açık Rıza ve Aydınlatma Kuralları
- **Tek Tıkla Aydınlatma:** Kayıt ekranında (`register_page.dart`) ve Ayarlar > KVKK Merkezi'nde (`kvkk_compliance_page.dart`) tam Aydınlatma Metni uygulama içi tek tıkla açılır.
- **Varsayılan İşaretsiz & Ayrı Kutucuklar:** Pazarlama/duyuru bildirimleri, hata/performans analitiği ve yurt dışı aktarım onayları varsayılan olarak `false` gelir ve birbirinden bağımsızdır.
- **Rızayı Geri Alma:** Kullanıcı **Ayarlar > Gizlilik ve Güvenlik > KVKK Merkezi** üzerinden her bir rızayı ayrı ayrı veya tek tıkla geri çekebilir.
- **Özellik Bazlı (Just-in-Time) İzinler:** Mikrofon ve kamera izinleri uygulama ilk açıldığında topluca değil, yalnızca arama başlatıldığında gerekçesi açıklanarak (`call_screen.dart`) talep edilir.

---

## 3. Üçüncü Parti SDK'lar ve Yurt Dışı Aktarım (KVKK m.9)

| Sağlayıcı / SDK | Kullanım Amacı | Aktarılan Veri | Aktarım Önlemi |
|---|---|---|---|
| **Google Firebase (Auth, Firestore, FCM)** | Giriş/çıkış, anlık mesajlaşma, push bildirimleri | UID, e-posta, şifreli (E2EE) mesaj yükü, FCM jetonu | TLS 1.3 + E2EE + Açık Rıza / Standart Sözleşme |
| **LiveKit Cloud (SFU)** | Sesli/görüntülü röle ve IP gizleme | Şifreli (DTLS-SRTP + E2EE) medya akışı | Uçtan uca FrameCryptor şifreleme |
| **İyzico** | Güvenli dijital ödeme | Yalnızca ödeme başlatma metadata'sı (kart verisi bizde tutulmaz) | PCI-DSS uyumlu ödeme sağlayıcısı |
| **Microsoft SQL Server (MSSQL)** | Ana ilişkisel veri deposu | Hesap, gönderi, sunucu, arama ve KVKK onay kayıtları | Şifreli TLS bağlantı + Firebase ID Token korumalı backend |

---

## 4. Saklama ve Periyodik İmha Süreleri
- **Aktif Hesap Verileri:** Hesap aktif olduğu sürece saklanır. Hesap silme talebiyle (`POST /api/kvkk/delete-account` + `FirestoreService.deleteUserData`) derhal silinir veya anonimleştirilir.
- **Geçici Mesaj Kuyruğu (WhatsApp Modu):** Mesaj alıcı cihazdaki yerel depoya yazıldığı anda sunucudan silinir.
- **Ödeme / Fatura Kayıtları:** 6102 sayılı TTK ve 213 sayılı VUK uyarınca 10 yıl saklanır, süre sonunda periyodik imha ile silinir.
- **Moderasyon & Güvenlik Kayıtları:** En fazla 2 yıl (5651 sayılı Kanun kapsamındaki trafik logları için mevzuat süreleri esas alınır).
- **KVKK Onay & Başvuru Kayıtları:** Rızanın geri alınmasından itibaren zamanaşımı süresi (3 yıl) boyunca ispat yükümlülüğü kapsamında saklanır.

---

## 5. Teknik ve İdari Tedbirler + Veri İhlali Müdahale Planı
### Teknik Tedbirler
- İletimde TLS/HTTPS + sertifika sabitleme (`pinned_http_client.dart`) ve uçtan uca şifreleme (`e2ee_service.dart`, `webrtc_e2ee_service.dart`).
- Saklamada güvenli depolama (`flutter_secure_storage`), TOTP 2FA, biyometrik kilit, rol bazlı erişim kontrolü (`authMiddleware`, `server_admin_policy.dart`), parametreli T-SQL sorguları (SQL Injection koruması), hız sınırlama (`rateLimiters.js`).
- Aramalarda IP adresi koruma (P2P `nobody`/`contacts` -> Relay/SFU) ve grup davet kısıtlaması.

### İdari Tedbirler & 72 Saatlik Veri İhlali Planı
1. **Tespit (0–6 saat):** Güvenlik olayı (`GhostGuard`, `admin_audit_logs`, sunucu logları) tespit edildiğinde etkilenen sistem izole edilir, oturum/anahtarlar iptal edilir.
2. **Değerlendirme (6–24 saat):** Etkilenen veri kategorileri, kişi sayısı ve olası sonuçlar kayıt altına alınır.
3. **Bildirim (En geç 72 saat):** KVKK m.12/5 uyarınca **Kişisel Verileri Koruma Kurumu'na (KVKK)** ve makul en kısa sürede etkilenen kullanıcılara bildirim yapılır.
4. **VERBİS Kontrolü:** Çalışan sayısı (>50) veya yıllık mali bilanço toplamı eşiği aşıldığında yahut ana faaliyet konusu özel nitelikli veri işleme haline geldiğinde VERBİS kaydı gerçekleştirilir ve yıllık periyodik ekip gizlilik eğitimi güncellenir.
