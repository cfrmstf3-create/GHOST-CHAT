# 👻 GHOST CHAT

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
