# 👻 GHOST CHAT

[![CI](https://img.shields.io/github/actions/workflow/status/cfrmstf3-create/GHOST-CHAT/quality-gates.yml?branch=main&label=CI&logo=githubactions&logoColor=white)](https://github.com/cfrmstf3-create/GHOST-CHAT/actions/workflows/quality-gates.yml)
[![SAST: CodeQL](https://img.shields.io/github/actions/workflow/status/cfrmstf3-create/GHOST-CHAT/codeql.yml?branch=main&label=SAST%3A%20CodeQL&logo=github)](https://github.com/cfrmstf3-create/GHOST-CHAT/actions/workflows/codeql.yml)
[![DAST: OWASP ZAP](https://img.shields.io/github/actions/workflow/status/cfrmstf3-create/GHOST-CHAT/owasp-zap.yml?branch=main&label=DAST%3A%20OWASP%20ZAP&logo=owasp)](https://github.com/cfrmstf3-create/GHOST-CHAT/actions/workflows/owasp-zap.yml)
[![SonarCloud Quality Gate](https://sonarcloud.io/api/project_badges/measure?project=cfrmstf3-create_GHOST-CHAT&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=cfrmstf3-create_GHOST-CHAT)
[![Stress Test: Grafana k6](https://img.shields.io/github/actions/workflow/status/cfrmstf3-create/GHOST-CHAT/k6-stress-test.yml?branch=main&label=Stress%20Test%3A%20Grafana%20k6&logo=k6&logoColor=white)](https://github.com/cfrmstf3-create/GHOST-CHAT/actions/workflows/k6-stress-test.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![KVKK: 6698 uyum hazırlığı](https://img.shields.io/badge/KVKK-6698%20uyum%20haz%C4%B1rl%C4%B1%C4%9F%C4%B1-2563EB.svg)](KVKK_COMPLIANCE.md)

> İlk beş rozet canlıdır; GitHub Actions ve SonarCloud'daki son sonucu gösterir. Rozetler otomasyon durumudur, bağımsız denetim veya sertifika değildir. Kapsam ve kanıtlar: [test kanıtı ve rozet durumu](SECURITY_BADGES_ROADMAP.md).

GHOST CHAT, arkadaşlarınla yazmak, konuşmak ve aynı odada buluşmak için yapılmış bir sohbet uygulamasıdır. Linux, Windows ve Android’de çalışır. Kendi sunucunu kurar, kanallara ayrılır, özel mesajları kilitli gönderirsin. Sesli arama vardır. Beş oda da vardır: kamp ateşi, kütüphane, ızgara, rakı masası ve olta. Odada yürürsün, bir sandalyeye oturursun, yakındakini daha yüksek duyarsın. Bas-konuş, kanalda yanıt, tepki, sabitleme ve arama vardır. Bir sunucuyu takip edebilirsin. Katıldığın sunucular, güncelleme ya da kısa bir bağlantı aksaklığında listeden silinmez.

Site: https://ghost-chat-ae9f9.web.app/

Kurulum dosyaları:

- Linux: https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Linux_Kurulum_x64.sh?download=true
- Windows: https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Kurulum_x64.exe?download=true
- Android: https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Android.apk?download=true

Linux paketini indirince şöyle kurarsın:

chmod +x GHOST_CHAT_Linux_Kurulum_x64.sh
./GHOST_CHAT_Linux_Kurulum_x64.sh

Geliştirirken Linux’ta ./run_linux.sh ile açılır. Derlenmiş dosya ghost_chat/build/linux/x64/release/bundle/ghost_chat yolundadır. Windows kurulum paketini yeniden üretmek için ghost_chat klasöründe powershell -ExecutionPolicy Bypass -File windows\installer\build_installer.ps1 çalıştırılır.

## CI/CD & Security Automation

`main` dalına yapılan her push'ta GitHub Actions şu kontrolleri çalıştırır ([`.github/workflows`](.github/workflows)):

| Workflow | Tetikleyici | Ne yapar |
|---|---|---|
| [`quality-gates.yml`](.github/workflows/quality-gates.yml) | push, PR | `dart analyze` ve `test/security` dahil tüm Flutter testleri. `iyzico-backend` ve Firebase Functions için derleme ve testler. OSV-Scanner ile tüm lock dosyalarında bilinen açık taraması; açık bulunursa iş başarısız olur. |
| [`codeql.yml`](.github/workflows/codeql.yml) (SAST) | push, PR, haftalık | GitHub CodeQL `security-extended` sorgularıyla JavaScript/TypeScript ve Python kodunu tarar. Bulgular Security > Code scanning sekmesinde görünür. |
| [`owasp-zap.yml`](.github/workflows/owasp-zap.yml) (DAST) | push, haftalık | Backend'i runner üzerinde başlatır ve OWASP ZAP Baseline pasif taramasını çalıştırır. |
| [`k6-stress-test.yml`](.github/workflows/k6-stress-test.yml) | push, haftalık | Grafana k6 ile backend'e smoke yük testi yapar. Rapora SHA-256 özetleri ve GitHub artifact attestation eklenir. |
| [`sonarcloud.yml`](.github/workflows/sonarcloud.yml) | push, PR | `ghost_chat/lib` (Dart) ve `iyzico-backend` (JavaScript) kodunu test kapsamıyla birlikte SonarCloud'a gönderir ve Quality Gate sonucunu bekler. |

Release workflow'ları ([`ci-cd-release.yml`](.github/workflows/ci-cd-release.yml), [`slsa-release.yml`](.github/workflows/slsa-release.yml)) elle ya da `v*.*.*` etiketiyle tetiklenir. GitLab'a geçilirse aynı kontrolleri GitLab SAST, Secret Detection ve SonarCloud ile çalıştıran hazır bir [`.gitlab-ci.yml`](.gitlab-ci.yml) de depoda bulunur.

Güvenlik standartları:

- Gizli anahtarlar depoya konmaz. `SONAR_TOKEN` gibi değerler yalnızca GitHub Actions secret olarak saklanır; `.env`, imzalama anahtarları ve Firebase platform dosyaları `.gitignore` ile dışarıda kalır.
- Bağımlılıklarda bilinen açık varsa CI kırmızıya düşer. Dependabot npm, pub, GitHub Actions ve Docker güncellemelerini haftalık önerir.
- CodeQL Dart dilini desteklemez. Dart kodu `dart analyze`, Dart güvenlik testleri ve SonarCloud Dart kurallarıyla denetlenir.
- CodeQL ve ZAP bulguları raporlanır ve Security sekmesinde ya da workflow artifact'lerinde incelenir. Rozetin yeşil olması taramanın başarıyla çalıştığını gösterir; tek başına "hiç bulgu yok" anlamına gelmez.
