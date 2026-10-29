# 👻 GHOST CHAT - Linux & Windows Çapraz Platform Masaüstü GUI

GHOST CHAT, hem **Linux** hem de **Windows** sistemlerinde çalışan modern, neon-dark temalı bir masaüstü GUI uygulamasıdır.

## 🚀 Çalıştırma

### 🐧 Linux:
```bash
./run_linux.sh
```
veya
```bash
cd ghost_chat
./build/linux/x64/release/bundle/ghost_chat
```

### 🪟 Windows:
Windows kullanıcıları doğrudan **Kurulum EXE'si** ile kurulum yapar:
- `dist\GhostChat_Setup_x64.exe` kurulum sihirbazını çift tıklayarak çalıştırın.
- Kurulum otomatik olarak Masaüstü ve Başlat Menüsü simgelerini oluşturur.

Geliştirici olarak yeni bir Setup EXE derlemek için:
```powershell
cd ghost_chat
powershell -ExecutionPolicy Bypass -File windows\installer\build_installer.ps1
```

Detaylı kullanım ve derleme rehberi için [DESKTOP_GUIDE.md](file:///home/kpojk/Masa%C3%BCst%C3%BC/GHOST-CHAT-main/DESKTOP_GUIDE.md) dosyasına göz atabilirsiniz.
