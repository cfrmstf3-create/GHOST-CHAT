# Üretim hazırlık kapıları

Bu dosya bir uygulama planıdır; tamamlandı işareti ancak ilgili ortamın çıktısı ve sorumlu onayı eklendiğinde verilebilir. Yerel depodaki yapılandırma, staging/production ortamında aynı ayarların bulunduğunu kanıtlamaz.

## Bu çalışma alanında görülen durum

- [x] PR/Main için Flutter analyze/test, backend test/build ve OSV tarama workflow'u tanımlı: `.github/workflows/quality-gates.yml`.
- [x] Düşük etkili authenticated flow ve kontrollü tek seferlik harici servis kontrolleri için k6 staging prosedürü: `tests/load/STAGING_RUNBOOK.md`.
- [x] Korumalı GitHub `staging` Environment'ı için tek VU flow workflow'u eklendi: `.github/workflows/staging-flow.yml`. İsteğe bağlı LiveKit token, Storage upload ve iyzico sandbox kontrolleri varsayılan kapalıdır.
- [ ] Staging servis akışlarının canlı koşusu ve artifact çıktısı. Bu çalışma alanında test token'ı, staging URL'si, Firebase servis hesabı, iyzico veya LiveKit sırrı mevcut değil. Bunları depoya eklemeyin; GitHub Actions `staging` environment secret'ları veya onaylı secret manager kullanın.
- [ ] Firebase/Storage yedekleme politikası ve geri yükleme tatbikatı. `ghost_chat/firebase.json` içinde yedekleme/retention hedefi tanımlı değil. Proje sahibi Console/IaC üzerinde hedef, sıklık, saklama, erişim ve bölge kararlarını uygulamalı; izole bir hedef projeye geri yüklemeyi göstermeli.
- [ ] MSSQL yedekleme ve geri yükleme tatbikatı. DB sağlayıcısı, yedekleme hedefi ve RPO/RTO bu çalışma alanından belirlenemiyor.
- [ ] İzleme/alarm alıcısı, olay sorumluları, anahtar rotasyonu ve veri ihlali tatbikatı. Bu ortamda bir on-call/olay sistemi tanımlı değil.
- [ ] Veri sorumlusu tüzel kişiliği, sağlayıcı sözleşmeleri, aktarım mekanizması ve aydınlatma metni hukuk/veri sorumlusu tarafından onaylanmalı.

## Staging koşusunu açma

GitHub'da `staging` adlı korumalı Environment oluşturun; yalnızca staging'e ait `BASE_URL`, `K6_AUTH_TOKEN`, `K6_USER_UID`, `K6_RECEIVER_UID`, `K6_RECEIVER_TOKEN` ve isteğe bağlı `K6_USER_EMAIL` Actions secret'larını ekleyin. Canlı üretim token'ı, service account JSON'u veya ödeme sırrı workflow'a vermeyin. Actions > **Staging Flow Check** ile önce tek VU mesaj/WebSocket akışını çalıştırın. Tek seferlik ödeme ve yükleme koşularını ayrı, izole sandbox'larda çalıştırın. Stress profili için hedef sahibinin yazılı onayı, izleme ve durdurma eşiği şarttır. Her koşu artifact'ine commit SHA, staging sürümü, test bayrakları ve sonuç özeti ekleyin; hiçbir token/secret değerini loglamayın.

## Yedekleme tatbikatı kanıtı

Her veri deposu için sahibi, veri sınıfı, yedek sıklığı, saklama süresi, şifreleme/erişim politikası, RPO ve RTO kaydedilmelidir. Son başarılı yedek zamanını ve checksum/iş kaydı kimliğini alın. Restore işlemini üretim üzerine değil ayrı bir staging/restore projesine yapın; örnek kayıt sayısı ve uygulama okuma doğrulamasını, geçen süreyi ve bulunan farkları saklayın. Yedek kopyalar da kişisel veri içerebilir; silme/retention ve erişim politikası bunları kapsamalıdır.

## KVKK hukuk inceleme girdileri

Uygulama aydınlatma metni `ghost_chat/lib/core/services/kvkk_service.dart` içinde; mevcut teknik ve idari iddialar ayrıca `KVKK_COMPLIANCE.md` içinde. İmza/onay öncesi gerçek veri envanteri ve akış şeması üzerinden en az şu maddeleri doğrulayın:

Uygulama içindeki aydınlatma metni (`kvkk_service.dart`) kullanıcıya şu anda `GHOSTECH` ve `kvkk@ghostchat.im` bilgilerini gösteriyor. Depoda bu unvanı/adresi doğrulayan kurumsal kayıt veya tüm mesaj/medya akışlarındaki E2EE kapsamını ispatlayan bağımsız teknik kanıt yok. Gerçek veri sorumlusu ve iletişim kanalı onaylanana kadar hukuk onayı verilmemelidir.

1. Veri sorumlusunun ticaret sicilindeki tam unvanı, adresi, varsa temsilcisi ve kullanılabilir başvuru adresi.
2. Veri kategorileri (hesap, kullanıcı içeriği, medya, cihaz/oturum, bildirim, güvenlik, ödeme/işlem); her kategori için amaç, m.5/m.6 şartı, toplama yöntemi, alıcı grubu, saklama ve imha süresi.
3. Firebase, LiveKit, ödeme, barındırma, hata izleme, arama/cache ve e-posta sağlayıcılarının gerçek bölgesi/rolleri, alt işleyenleri ve sözleşmeleri.
4. Yurt dışı aktarımın güncel KVKK m.9 yoluna dayanağı ve gerekli bildirim/kayıt. Uygulamadaki kullanıcı rızası kutucuğu tek başına aktarım mekanizmasının kanıtı olarak sunulmamalı.
5. Gerçek E2EE kapsamı: her mesaj/kanal/medya türünün şifreleme durumu ve sağlayıcıların gördüğü metadata. Kanıtlanmayan tüm içerik için E2EE iddiası kullanmayın.
6. Hak başvurusu, erişim dışa aktarımı ve hesap silmenin tüm Firestore/MSSQL/Storage/Auth/backup kopyalarında uçtan uca çalışması; cevap SLA ve yetkili operatör süreci.
7. İhlal tespit, kayıt, Kurum ve ilgili kişi bildirim sorumluları/timing, irtibatlar ve tatbikat kaydı.

## Resmi referanslar

- KVKK Kurumu, [Aydınlatma Yükümlülüğü](https://www.kvkk.gov.tr/Icerik/2033/Aydinlatma-Yukumlulugu-) ve [Aydınlatma Yükümlülüğü Kamuoyu Duyurusu](https://www.kvkk.gov.tr/Icerik/6765/AYDINLATMA-YUKUMLULUGUNUN-YERINE-GETIRILMESI-HAKKINDA-KAMUOYU-DUYURUSU).
- KVKK Kurumu, [Yurt Dışına Aktarım](https://www.kvkk.gov.tr/Icerik/2053/Yurtdisina-Aktarim) ve [Standart Sözleşmeler Duyurusu](https://www.kvkk.gov.tr/Icerik/8170/Yurt-Disina-Kisisel-Veri-Aktariminda-Kullanilacak-Standart-Sozlesmelerde-Dikkat-Edilmesi-Gereken-Hususlara-Iliskin-Kamuoyu-Duyurusu).
- KVKK Kurumu, [Veri İhlali Bildirimi](https://www.kvkk.gov.tr/Icerik/5362/Veri-Ihlali-Bildirimi).

Bu referanslar teknik ekibe kontrol noktası sağlar; somut veri akışlarının hukuki değerlendirmesi ve resmi onay yerine geçmez.
