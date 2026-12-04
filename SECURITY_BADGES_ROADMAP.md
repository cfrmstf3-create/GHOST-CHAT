# Ghost Chat — Resmi Stres Testi & Güvenlik Rozetleri Alma Rehberi

Bu rehber, projenizde hazır kurulu olan **4 prestijli rozeti** ve **Grafana k6 resmi stres testi raporunu** birkaç dakikada aktif edip web sitenize/deponuza eklemeniz için hazırlanmıştır.

---

## 1. Grafana k6 Resmi Stres Testi + Grafana Panosu
- **Test Planı:** `tests/load/TEST_PLAN.md`
- **Senaryo:** `tests/load/k6_ghost_chat_stress.js`
- **Grafana Panosu:** `deploy/platform/grafana/provisioning/dashboards/k6-stress-test.json`

### Tek Komutla Çalıştır ve Kanıt Arşivle (Windows PowerShell)
```powershell
.\tests\load\run_k6_official.ps1 -Profile smoke -BaseUrl http://127.0.0.1:3000
# Canlı VPS kırılma noktası (breakpoint) testi + Grafana Remote Write:
.\tests\load\run_k6_official.ps1 -Profile breakpoint -BaseUrl https://SUNUCU_ADRESIN -PrometheusRwUrl http://SUNUCU_ADRESIN:9090/api/v1/write
```
Üretilen klasörde (`tests/load/results/<zaman_damgasi>/`) ham `k6_raw_metrics.json`, `k6_summary.json`, `k6_report.html` (tarayıcıdan **PDF olarak yazdır** diyerek resmi PDF raporu alınır) ve değişmezlik kanıtı `SHA256SUMS.txt` otomatik oluşur.

---

## 2. OpenSSF Best Practices Badge (Ücretsiz — Linux Foundation)
Projede tüm Passing + Silver ön koşulları hazırlandı:
- ✅ `LICENSE` (MIT)
- ✅ `SECURITY.md` (48 saat yanıt SLA + özel bildirim kanalı)
- ✅ `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`
- ✅ `.github/dependabot.yml` + `.github/workflows/codeql.yml` (SAST)
- ✅ 189+ otomatik Flutter testi + 10+ Node.js testi

**Rozeti Almak İçin (5 dk):**
1. GitHub hesabınızın kısıtlaması kalkıp `main` dalını push ettikten sonra `https://www.bestpractices.dev/en` adresine GitHub ile giriş yapın.
2. **Add Project** → `https://github.com/gezgin1314/GHOST-CHAT` ekleyin.
3. Formda yukarıdaki dosya linklerini işaretleyin → size verilen `<PROJECT_ID>` ile rozet otomatik aktif olur.

---

## 3. SLSA Level 3 Build Provenance (Google & Linux Foundation)
- **Hazır İş Akışı:** `.github/workflows/slsa-release.yml` (`actions/attest-build-provenance@v2`)
- **Nasıl Çalışır:** GitHub'da yeni bir sürüm etiketi (`git tag v4.3.0 && git push origin v4.3.0`) oluşturduğunuzda GitHub Actions hem **Android APK** hem **Windows Kurulum `.exe`** paketini izole bulut ortamında derler, `SHA256SUMS` üretir ve kriptografik **SLSA Level 3** kanıtını (attestation) imzalar.
- **Doğrulama Komutu (Kurumsal Müşteriler İçin):**
  ```bash
  gh attestation verify GhostChat_Setup_v4.3.0_x64.exe --owner gezgin1314
  ```

---

## 4. SonarCloud Quality Gate ("Passed" Rozeti)
- **Hazır Yapılandırma:** `sonar-project.properties` + `.github/workflows/sonarcloud.yml`
- **Aktif Etmek İçin (2 dk):**
  1. `https://sonarcloud.io` adresine GitHub ile giriş yapın (açık kaynak için ücretsiz).
  2. `gezgin1314/GHOST-CHAT` deposunu seçin ve üretilen **`SONAR_TOKEN`** anahtarını GitHub deposu **Settings → Secrets and variables → Actions → New repository secret** altına `SONAR_TOKEN` adıyla ekleyin.
  3. İlk push'ta otomatik taranır ve resmi `Quality Gate: Passed` rozetini `README.md` + web sitenize gömebilirsiniz.

---

## 5. OWASP ZAP Resmi Güvenlik Tarama Raporu (HTML / PDF)
- **GitHub Actions Otomatik Tarama:** `.github/workflows/owasp-zap.yml` her push'ta ve her Pazartesi 04:00'te backend'i ayağa kaldırıp resmi `report_html.html` + `report_md.md` + `report_json.json` çıktılarını **Actions → Artifacts → `owasp-zap-official-report`** altına yükler.
- **Yerel Docker ile Anında Rapor:**
  ```powershell
  .\deploy\security\run_owasp_zap_local.ps1 -TargetUrl http://host.docker.internal:3000
  ```
  Oluşan `reports/owasp-zap/<tarih>/zap_report.html` dosyasını tarayıcıda açıp **PDF Kaydet** ile resmi sertifika/rapor olarak paylaşabilirsiniz.
