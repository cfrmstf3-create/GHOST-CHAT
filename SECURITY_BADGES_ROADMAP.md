# GHOST CHAT — Test Kanıtı ve Rozet Durumu

Bu belge sonuçları birbirine karıştırmamak için test kanıtı, hizmet rozeti ve üçüncü taraf sertifikasyonunu ayrı tutar. Bu çalışma alanında henüz herhangi bir sağlayıcı hesabında Ghost Chat için onay/rozet alındığı doğrulanmış değildir.

## Yük testi (Grafana k6)

- Senaryo ve profiller: [`tests/load/k6_ghost_chat_stress.js`](tests/load/k6_ghost_chat_stress.js), [`tests/load/TEST_PLAN.md`](tests/load/TEST_PLAN.md)
- Çalıştırıcı: [`tests/load/run_k6_official.ps1`](tests/load/run_k6_official.ps1)
- Koşu raporu/ham ölçüm: `tests/load/results/<UTC timestamp>/`
- SHA-256: rapor paketindeki `SHA256SUMS.txt` dosyasıyla dosya bütünlüğü kontrolü yapılabilir.

k6 bir test aracıdır; kendi başına akreditasyon, onay veya sertifika rozeti vermez. Rapor yalnızca ölçülen hedef, yük profili, k6 sürümü, koşu zamanı ve gözlenen sonuçlar için kanıttır. Testi çalıştıran ekibin ürettiği rapor bağımsız denetim değildir. Yetkili hedef dışına yük gönderilmemelidir.

### 4 Aralık 2026 yerel koşuları

- **Smoke:** 50 VU, 45,2 sn, 11.790 HTTP isteği, %0 hata, P95 0,97 ms, P99 1,28 ms; WebSocket connection handshake 100% (token verilmedi, uygulama kimlik doğrulaması yapılmadı). Kanıt: `tests/load/results/20261204_145516/`.
- **Stress (önceki başarısız koşu):** 998 VU tepe, 165,1 sn, 525.134 HTTP isteği, %3,6 hata; k6 başarısız kod 99. Yerel Windows yük üreticisinde TCP bağlantı/soket tükenmesi görüldü. Kanıt: `tests/load/results/20261204_143042/`.
- **Stress (son başarılı koşu):** 1.100 VU hedefiyle 1097 ölçülen tepe, 165,2 sn, 362.757 HTTP isteği, %0 hata, P95 1,55 ms, P99 3,56 ms; 3.907 WebSocket handshake örneğinin %100'ü başarılı. HTTP hata oranı, P95/P99 ve WS eşiklerinin hepsi k6 özetinde `ok: true`. Bu yerel `/health`, aralıklı `/metrics` ve WS handshake senaryosudur; token verilmediğinden WS uygulama kimlik doğrulaması veya mesaj akışı yük testi değildir. Kanıt: `tests/load/results/20261204_151606/`.
- **Mesaj akışı:** Firebase Auth Emulator kullanan tek VU/30 sn testte 6 iterasyon, 30 HTTP isteği, 36/36 check, %0 HTTP hata, enqueue/drain/ack %100 ve WebSocket auth %100. P95 yaklaşık 5.013 ms olduğundan bu yalnızca işlev doğrulaması; performans başarısı değildir. Kanıt: `tests/load/results/20261204_150237/`.
- **Mesaj akışı (yeniden koşu):** Yerel Firebase Auth Emulator + yerel backend, 1 VU/30 sn; 6 iterasyon, 30 HTTP isteği, 36/36 check, HTTP hata oranı %0, mesaj akışı 6/6, WS auth 2/2. k6 eşikleri geçti. HTTP P95 yaklaşık 5.017 sn; flow profili gecikme eşiği uygulamadığından performans başarısı olarak yorumlanmamalıdır. Kanıt: `tests/load/results/flow_auth_20261204/`.
- Dosya yükleme, LiveKit token ve iyzico sandbox akışları gerekli ayrı Storage/LiveKit/sandbox kaynakları olmadığı için çalıştırılmadı.

### Flutter statik analiz ve test

4 Aralık 2026'da Dart analyzer `ghost_chat/lib` ve `ghost_chat/test` üzerinde 0 tanı verdi; tam Flutter test takımı 197/197 geçti. Koşu günlüğü `tests/load/results/flow_auth_20261204/flutter_test.log` içindedir. Bu yerel doğrulamadır; sağlayıcı sertifikası değildir.

Yerel ZAP baseline, CSP düzeltmesinden sonra 3 URL keşfetti ve `tests/security/results/20261204_144414/zap-baseline.json` içinde 0 alert raporladı. Bu yalnızca yerel backend'in küçük yüzeyini pasif tarar; kimlik doğrulamalı uçları veya tam sızma testini kapsamaz.

## Rozetlerin bağlı olduğu depo

README rozetleri `github.com/cfrmstf3-create/GHOST-CHAT` deposundaki workflow'lara bağlıdır. Eski rozetler `gezgin1314/GHOST-CHAT` adresine baktığı ve orada workflow koşusu olmadığı için "no status" gösteriyordu. Rozetler ancak depoya ilk push'tan ve workflow'lar bir kez çalıştıktan sonra durum gösterir. GitLab'a geçilirse aynı kontroller [`.gitlab-ci.yml`](.gitlab-ci.yml) ile çalışır (test, GitLab SAST + Secret Detection, SonarCloud). GitLab'ın ücretsiz SAST analizörleri Dart'ı taramaz; Dart için Advanced SAST (Ultimate) gerekir.

## SonarQube Cloud

Depoda Sonar tarama workflow'u ve `sonar-project.properties` bulunur. Workflow, `SONAR_TOKEN` yokken tarama adımını atlar; bu nedenle dosyanın bulunması “Quality Gate Passed” anlamına gelmez. Bu çalışma alanında `.git` geçmişi/remote yok ve `SONAR_TOKEN` da tanımlı değil. SonarQube Cloud hesabında GitHub deposu içe aktarılıp token GitHub Actions secret olarak ayarlandıktan ve workflow çalıştıktan sonra sağlayıcıdaki kalite kapısı doğrulanabilir. Quality Gate, tanımlı kod kalite koşullarının sonucudur; genel ürün güvenliği sertifikası değildir.

## OpenSSF Best Practices Badge

Rozet, proje sahibinin kanıt bağlantılarıyla doldurduğu kriter tabanlı self-assessment'tır. Depoda `LICENSE`, `SECURITY.md` gibi bazı dayanaklar olması rozet kazanıldığı anlamına gelmez. `bestpractices.dev` üzerinde proje kaydı açıp kriterleri gerçekten karşılayan kanıtlarla yanıtlayın ve sağlayıcı tarafından verilen badge durumunu doğrulayın. Silver/Gold seviyesi için ilgili tüm kriterler ayrı ayrı karşılanmalıdır.

## OWASP ZAP

`.github/workflows/owasp-zap.yml` yerel backend'e ZAP Baseline taraması çalıştırmayı ve rapor artifact'i üretmeyi amaçlar. Sonuç bir otomatik tarama çıktısıdır; OWASP onayı, resmi sızma testi sertifikası veya stres testi belgesi değildir. Baseline taraması kapsamlı manuel pentest yerine geçmez. Çalışma sonucu GitHub Actions artifact'inden ve ZAP raporundaki uyarı/alert'lerden kontrol edilmeli.

## Snyk

4 Aralık 2026 tarihinde Snyk CLI 1.1309.1, kullanıcının bağlı `cfrmstf` hesabıyla üç Node.js manifestini taradı. Sonuç: kök proje 29 bağımlılık, iyzico backend 325 bağımlılık ve Firebase Functions 273 bağımlılık; her üç taramada 0 bilinen açık/vulnerable path. Ham sağlayıcı JSON çıktıları `tests/security/results/snyk_final_20261204/` içindedir. Snyk Monitor anlık görüntüleri ve yeni açıklanan açıklar için e-posta izleme kayıtları:

- [GHOST-CHAT-main](https://app.snyk.io/org/cfrmstf/project/918a4f79-432c-42b6-a8d9-2a9af8719989/history/fea9209c-a775-4531-8cc8-093061d03ec0)
- [iyzico backend](https://app.snyk.io/org/cfrmstf/project/ee1d6e77-e3f6-4720-86b0-ef96c472dc64/history/a13e7d6a-1252-4a7e-aee9-e0c013a0c3ae)
- [Firebase Functions](https://app.snyk.io/org/cfrmstf/project/44578624-e414-48f3-a6ce-f9b015829f9e/history/06c13562-020b-4c56-b807-45a72db1e097)

Bu, sağlayıcı hesabında doğrulanabilir bağımlılık taraması ve izleme kaydıdır; Snyk tarafından verilmiş genel ürün güvenliği sertifikası veya herkese açık rozet değildir. Tarama kapsamı bu üç npm manifestiyle sınırlıdır; diğer diller/platformlar ve kaynak kod SAST sonucu olarak yorumlanmamalıdır. Halka açık repo bağlantısı olmadan Snyk proje rozeti oluşturulmadı.

## Microsoft Windows App Certification Kit (WACK)

WACK Windows paketleri için yerel ön kontrol aracıdır; çalıştırılan her `.exe` için genel sertifika vermez. Microsoft'un güncel dokümantasyonu WACK'in kullanımdan kaldırıldığını ve artık sürdürülmediğini, Partner Center değerlendirmesinin resmî sertifikasyon adımı olduğunu belirtiyor. Bu projedeki mevcut Windows installer için WACK paketi/Store submission kanıtı yok. Microsoft Store sertifikasyonu için uygun dağıtım paketi Partner Center'a gönderilip Microsoft tarafından onaylanmalıdır.

## Resmî/onaylı belge ihtiyacı

Akredite sertifika gerekiyorsa test kapsamı ve standardı (ör. ISO/IEC 17025 kapsamında ilgili laboratuvarın test alanı) belirlenmeli, laboratuvarın akreditasyon kapsamı doğrulanmalı ve testi o kuruluş yaptırmalıdır. Otomatik araçların raporlarını “resmî sertifika” diye adlandırmayın.
