@echo off
setlocal
set "ROOT=%~dp0"
set "UNITY=%UNITY_EDITOR%"
if "%UNITY%"=="" set "UNITY=%LOCALAPPDATA%\Unity\Hub\Editor\6000.0.58f2\Editor\Unity.exe"
if not exist "%UNITY%" set "UNITY=C:\Program Files\Unity\Hub\Editor\6000.0.58f2\Editor\Unity.exe"
if not exist "%UNITY%" (
  echo Unity editor bulunamadi.
  echo Unity Hub ile Unity 6 kur, sonra:
  echo   set UNITY_EDITOR=C:\yol\Unity.exe
  echo   build_player.bat
  exit /b 1
)
"%UNITY%" -batchmode -nographics -quit -accept-apiupdate -buildTarget Win64 -projectPath "%ROOT%GhostRoom" -executeMethod GhostRoomBuild.BuildHost -logFile -
if errorlevel 1 exit /b 1
echo Windows oynatici: %ROOT%build\windows\GhostRoom.exe
set "APP_RELEASE=%ROOT%..\build\windows\x64\runner\Release"
if not exist "%APP_RELEASE%\ghost_chat.exe" (
  echo Flutter Windows Release bulunamadi; once uygulamayi derle.
  exit /b 1
)
set "APP_UNITY=%APP_RELEASE%\unity\build\windows"
if not exist "%APP_UNITY%" mkdir "%APP_UNITY%"
robocopy "%ROOT%build\windows" "%APP_UNITY%" /E /NFL /NDL /NJH /NJS /NP
if errorlevel 8 exit /b 1
echo Unity oda motoru Flutter Release paketine eklendi.
