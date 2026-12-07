#!/usr/bin/env bash
# =====================================================================
# GHOST CHAT - Linux Üzerinden Windows x64 Release & Inno Setup EXE Üretici
# MinGW-w64 + Flutter Windows Release Engine + Wine gen_snapshot & ISCC
# =====================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$PROJECT_ROOT/.." && pwd)"

FLUTTER_ROOT="/home/kpojk/flutter"
DART_AOT="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dartaotruntime"
FRONTEND_SNAPSHOT="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/snapshots/frontend_server_aot.dart.snapshot"
PATCHED_SDK="$FLUTTER_ROOT/bin/cache/artifacts/engine/common/flutter_patched_sdk_product"
WIN_ENGINE_REL="$FLUTTER_ROOT/bin/cache/artifacts/engine/windows-x64-release"
WIN_ENGINE_DEV="$FLUTTER_ROOT/bin/cache/artifacts/engine/windows-x64"
ICU_DAT="$FLUTTER_ROOT/bin/cache/artifacts/engine/linux-x64/icudtl.dat"
ISCC_EXE="/home/kpojk/.wine/drive_c/InnoSetup/ISCC.exe"

OUT_REL="$PROJECT_ROOT/build/windows/x64/runner/Release"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cd "$PROJECT_ROOT"

echo "========================================================"
echo "  GHOST CHAT - Windows x64 Cross-Compiler & Setup EXE"
echo "========================================================"

mkdir -p "$OUT_REL/data" "$PROJECT_ROOT/dist"

# 1. Flutter Assets Bundle
echo "[1/5] Flutter asset paketi hazırlanıyor..."
if [[ -d "$PROJECT_ROOT/build/linux/x64/release/bundle/data/flutter_assets" ]]; then
  rm -rf "$OUT_REL/data/flutter_assets"
  cp -a "$PROJECT_ROOT/build/linux/x64/release/bundle/data/flutter_assets" "$OUT_REL/data/flutter_assets"
else
  "$FLUTTER_ROOT/bin/flutter" build bundle --asset-dir="$OUT_REL/data/flutter_assets"
fi
cp -f "$ICU_DAT" "$OUT_REL/data/icudtl.dat"
cp -f "$WIN_ENGINE_REL/flutter_windows.dll" "$OUT_REL/flutter_windows.dll"

# 2. Dart AOT Kernel (.dill) -> Windows x64 app.so
echo "[2/5] Dart AOT kodu Windows x64 (app.so) için derleniyor..."
"$DART_AOT" "$FRONTEND_SNAPSHOT" \
  --sdk-root "$PATCHED_SDK/" \
  --target=flutter \
  --no-print-incremental-dependencies \
  -DFLUTTER_WEB_AUTO_DETECT=true \
  -Ddart.vm.profile=false \
  -Ddart.vm.product=true \
  --aot \
  --tfa \
  --target-os windows \
  --packages "$PROJECT_ROOT/.dart_tool/package_config.json" \
  --output-dill "$WORK_DIR/app.dill" \
  package:ghost_chat/main.dart

WIN_APP_SO_Z="Z:$(echo "$WORK_DIR/app.so" | sed 's|/|\\|g')"
WIN_DILL_Z="Z:$(echo "$WORK_DIR/app.dill" | sed 's|/|\\|g')"
WINEDEBUG=-all wine "$WIN_ENGINE_REL/gen_snapshot.exe" \
  --deterministic \
  --snapshot_kind=app-aot-elf \
  --elf="$WIN_APP_SO_Z" \
  "$WIN_DILL_Z"

if [[ ! -s "$WORK_DIR/app.so" ]]; then
  echo "[HATA] Windows AOT app.so oluşturulamadı!" >&2
  exit 1
fi
cp -f "$WORK_DIR/app.so" "$OUT_REL/data/app.so"

# 3. Native Win32 Plugin Bridge (URL Launcher ShellExecuteW + Desktop REST Fallback)
echo "[3/5] Win32 C++ Runner ve gömülü ikon derleniyor (MinGW-w64)..."
cat > "$WORK_DIR/win_plugin_registrant.cc" <<'EOF_CPP'
#include "flutter/generated_plugin_registrant.h"
#include <windows.h>
#include <shellapi.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <memory>
#include <string>

namespace {
std::wstring Utf8ToWide(const std::string& str) {
  if (str.empty()) return std::wstring();
  int count = MultiByteToWideChar(CP_UTF8, 0, str.c_str(), (int)str.size(), nullptr, 0);
  std::wstring wstr(count, 0);
  MultiByteToWideChar(CP_UTF8, 0, str.c_str(), (int)str.size(), &wstr[0], count);
  return wstr;
}
}  // namespace

void RegisterPlugins(flutter::PluginRegistry* registry) {
  static auto registrar = std::make_unique<flutter::PluginRegistrarWindows>(
      registry->GetRegistrarForPlugin("UrlLauncherWindows"));
  static auto url_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "plugins.flutter.io/url_launcher_windows",
          &flutter::StandardMethodCodec::GetInstance());

  url_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        std::string url;
        if (args) {
          auto it = args->find(flutter::EncodableValue("url"));
          if (it != args->end() && std::holds_alternative<std::string>(it->second)) {
            url = std::get<std::string>(it->second);
          }
        }
        if (call.method_name() == "canLaunch") {
          result->Success(flutter::EncodableValue(!url.empty()));
        } else if (call.method_name() == "launch" || call.method_name() == "launchUrl") {
          std::wstring wurl = Utf8ToWide(url);
          HINSTANCE res = ShellExecuteW(nullptr, L"open", wurl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
          result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(res) > 32));
        } else {
          result->NotImplemented();
        }
      });
}
EOF_CPP

# Runner.rc Windows ters eğik çizgi yolunu MinGW windres için uyarla ve derle
sed 's|resources\\\\app_icon.ico|resources/app_icon.ico|g' \
  "$PROJECT_ROOT/windows/runner/Runner.rc" > "$WORK_DIR/Runner_mingw.rc"

x86_64-w64-mingw32-windres \
  -I "$PROJECT_ROOT/windows/runner" \
  "$WORK_DIR/Runner_mingw.rc" \
  -O coff -o "$WORK_DIR/runner_res.o"

WRAPPER_DIR="$WIN_ENGINE_DEV/cpp_client_wrapper"
x86_64-w64-mingw32-g++ -O2 -std=c++17 \
  -DUNICODE -D_UNICODE -DNOMINMAX -D_CRT_SECURE_NO_WARNINGS \
  -DFLUTTER_VERSION='"2.5.0"' \
  -DFLUTTER_VERSION_MAJOR=2 -DFLUTTER_VERSION_MINOR=5 \
  -DFLUTTER_VERSION_PATCH=0 -DFLUTTER_VERSION_BUILD=1 \
  -I "$PROJECT_ROOT/windows" \
  -I "$PROJECT_ROOT/windows/runner" \
  -I "$WIN_ENGINE_REL" \
  -I "$WRAPPER_DIR/include" \
  "$PROJECT_ROOT/windows/runner/main.cpp" \
  "$PROJECT_ROOT/windows/runner/flutter_window.cpp" \
  "$PROJECT_ROOT/windows/runner/win32_window.cpp" \
  "$PROJECT_ROOT/windows/runner/utils.cpp" \
  "$WORK_DIR/win_plugin_registrant.cc" \
  "$WRAPPER_DIR/core_implementations.cc" \
  "$WRAPPER_DIR/plugin_registrar.cc" \
  "$WRAPPER_DIR/standard_codec.cc" \
  "$WRAPPER_DIR/flutter_engine.cc" \
  "$WRAPPER_DIR/flutter_view_controller.cc" \
  "$WORK_DIR/runner_res.o" \
  "$OUT_REL/flutter_windows.dll" \
  -municode -mwindows -static-libgcc -static-libstdc++ -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic \
  -ldwmapi -lshlwapi -lshell32 -lole32 -luuid -luser32 -lgdi32 -ladvapi32 \
  -o "$OUT_REL/ghost_chat.exe"

echo "[4/5] ghost_chat.exe PE64 binary doğrulaması:"
file "$OUT_REL/ghost_chat.exe"

# 4. Inno Setup ile tek parça GHOST_CHAT_Kurulum_x64.exe üretimi
echo "[5/5] Inno Setup 6 ile GHOST_CHAT_Kurulum_x64.exe paketleniyor..."
STAGE_WIN="$WORK_DIR/stage"
OUT_SETUP_DIR="$WORK_DIR/out"
mkdir -p "$STAGE_WIN" "$OUT_SETUP_DIR"

cp -a "$OUT_REL/." "$STAGE_WIN/"
mkdir -p "$STAGE_WIN/resources"
cp -f "$PROJECT_ROOT/windows/runner/resources/app_icon.ico" "$STAGE_WIN/resources/app_icon.ico"

WIN_STAGE_Z="Z:$(echo "$STAGE_WIN" | sed 's|/|\\|g')"
WIN_OUT_Z="Z:$(echo "$OUT_SETUP_DIR" | sed 's|/|\\|g')"

cat > "$WORK_DIR/setup.iss" <<EOF_ISS
[Setup]
AppId={{8E4F923C-A42A-4B6D-91E2-934C75B1F901}}
AppName=GHOST CHAT
AppVersion=2.5.0
AppPublisher=GHOSTECH
AppPublisherURL=https://ghost-chat-ae9f9.web.app
DefaultDirName={autopf}\GHOST CHAT
ChangesAssociations=yes
DisableProgramGroupPage=yes
SetupIconFile=${WIN_STAGE_Z}\resources\app_icon.ico
UninstallDisplayIcon={app}\ghost_chat.exe
OutputDir=${WIN_OUT_Z}
OutputBaseFilename=GHOST_CHAT_Kurulum_x64
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "quicklaunchicon"; Description: "Hizli Baslat simgesi olustur"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "${WIN_STAGE_Z}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\GHOST CHAT"; Filename: "{app}\ghost_chat.exe"
Name: "{autodesktop}\GHOST CHAT"; Filename: "{app}\ghost_chat.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\ghost_chat.exe"; Description: "{cm:LaunchProgram,GHOST CHAT}"; Flags: nowait postinstall skipifsilent
EOF_ISS

WIN_ISS_Z="Z:$(echo "$WORK_DIR/setup.iss" | sed 's|/|\\|g')"
WINEDEBUG=-all wine "$ISCC_EXE" "$WIN_ISS_Z"

if [[ ! -s "$OUT_SETUP_DIR/GHOST_CHAT_Kurulum_x64.exe" ]]; then
  echo "[HATA] Inno Setup kurulum EXE dosyasını üretemedi!" >&2
  exit 1
fi

cp -f "$OUT_SETUP_DIR/GHOST_CHAT_Kurulum_x64.exe" "$PROJECT_ROOT/dist/GHOST_CHAT_Kurulum_x64.exe"
cp -f "$PROJECT_ROOT/dist/GHOST_CHAT_Kurulum_x64.exe" "$REPO_ROOT/GHOST_CHAT_Kurulum_x64.exe"
echo "✅ Windows Kurulum EXE hazır: $REPO_ROOT/GHOST_CHAT_Kurulum_x64.exe"
ls -lh "$REPO_ROOT/GHOST_CHAT_Kurulum_x64.exe"
