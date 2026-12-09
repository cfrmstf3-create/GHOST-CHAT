Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!ifndef PROJECT_ROOT
  !define PROJECT_ROOT "${__FILEDIR__}\..\.."
!endif

!define APP_NAME "GHOST CHAT"
!define APP_VERSION "4.4.0"
!define APP_PUBLISHER "Ghost Chat"
!define APP_EXE "ghost_chat.exe"
!define APP_RELEASE "${PROJECT_ROOT}\build\windows\x64\runner\Release"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\GhostChat"

Name "${APP_NAME} ${APP_VERSION}"
Caption "${APP_NAME} Kurulum"
UninstallCaption "${APP_NAME} Kaldırma"
OutFile "${PROJECT_ROOT}\..\dist\GHOST-CHAT-Setup-${APP_VERSION}.exe"
InstallDir "$PROGRAMFILES64\Ghost Chat"
InstallDirRegKey HKLM "${UNINSTALL_KEY}" "InstallLocation"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
SetCompressorDictSize 64
SetOverwrite ifnewer
ShowInstDetails nevershow
ShowUnInstDetails nevershow
BrandingText "GHOST CHAT"

VIProductVersion "4.3.3.0"
VIAddVersionKey "ProductName" "${APP_NAME}"
VIAddVersionKey "ProductVersion" "${APP_VERSION}"
VIAddVersionKey "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey "FileDescription" "${APP_NAME} Windows Installer"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
VIAddVersionKey "LegalCopyright" "Copyright (C) 2026 Ghost Chat"

!define MUI_ICON "${PROJECT_ROOT}\windows\runner\resources\app_icon.ico"
!define MUI_UNICON "${PROJECT_ROOT}\windows\runner\resources\app_icon.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "GHOST CHAT'ı başlat"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Turkish"
!insertmacro MUI_LANGUAGE "English"

Section "Ghost Chat ve Unity oda motoru" SEC_APP
  SetShellVarContext current

  ; Kurulum, temiz Windows makinelerinde de çalışsın diye x64 VC++ runtime'ını kurar.
  SetOutPath "$PLUGINSDIR"
  File /oname=vc_redist.x64.exe "${PROJECT_ROOT}\windows\installer\deps\vc_redist.x64.exe"
  DetailPrint "Microsoft Visual C++ çalışma zamanı denetleniyor..."
  ExecWait '"$PLUGINSDIR\vc_redist.x64.exe" /install /quiet /norestart' $0
  ${If} $0 != 0
  ${AndIf} $0 != 1638
  ${AndIf} $0 != 3010
    MessageBox MB_ICONSTOP "Microsoft Visual C++ çalışma zamanı kurulamadı (kod: $0). Kuruluma devam edilemiyor."
    Abort
  ${EndIf}

  SetOutPath "$INSTDIR"
  File /r "${APP_RELEASE}\*.*"

  CreateDirectory "$SMPROGRAMS\GHOST CHAT"
  CreateShortcut "$SMPROGRAMS\GHOST CHAT\GHOST CHAT.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
  CreateShortcut "$SMPROGRAMS\GHOST CHAT\GHOST CHAT'ı Kaldır.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\GHOST CHAT.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\${APP_EXE}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$DESKTOP\GHOST CHAT.lnk"
  Delete "$SMPROGRAMS\GHOST CHAT\GHOST CHAT.lnk"
  Delete "$SMPROGRAMS\GHOST CHAT\GHOST CHAT'ı Kaldır.lnk"
  RMDir "$SMPROGRAMS\GHOST CHAT"
  DeleteRegKey HKLM "${UNINSTALL_KEY}"
  RMDir /r "$INSTDIR"
SectionEnd
