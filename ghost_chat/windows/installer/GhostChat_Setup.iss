; =====================================================================
; GHOST CHAT - Windows Kurulum Sihirbazi (Inno Setup Script)
; Bu script, Flutter Windows Release derlemesini tek parca bir Kurulum EXE'sine
; (GhostChat_Setup_x64.exe) donusturur.
; =====================================================================

#define MyAppName "GHOST CHAT"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "GHOSTECH"
#define MyAppURL "https://ghostchat.im"
#define MyAppExeName "ghost_chat.exe"
#define MyAppAssocName MyAppName + " File"
#define MyAppAssocExt ".ghost"
#define MyAppAssocKey StringChange(MyAppAssocName, " ", "") + MyAppAssocExt

[Setup]
; Uygulama Kimligi (GUID)
AppId={{8E4F923C-A42A-4B6D-91E2-934C75B1F901}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
ChangesAssociations=yes
DisableProgramGroupPage=yes
; GHOSTECH Ikonu
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
; Cikti Bilgileri
OutputDir=..\..\dist
OutputBaseFilename=GhostChat_Setup_x64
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
; Ana Calistirilabilir Dosya (Release Derlemesi)
Source: "..\..\build\windows\x64\runner\Release\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
; Tum Bagimli DLL'ler ve Veri Klasorleri (WebRTC, Flutter Engine, Plugin'ler)
Source: "..\..\build\windows\x64\runner\Release\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
; Logo ve ikon
Source: "..\runner\resources\app_icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\app_icon.ico"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\app_icon.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
