# =====================================================================
# GHOST CHAT - Windows Kurulum EXE (Installer) Uretici
# =====================================================================
# Bu betik, Ghost Chat uygulamasini Release olarak derler ve
# Inno Setup ile tek parca GhostChat_Setup_x64.exe kurulum dosyasini olusturur.
# =====================================================================

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "   GHOST CHAT - Windows Setup EXE Derleme Araci     " -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Resolve-Path "$scriptDir\..\.."
Set-Location $projectRoot

# 1. Bagimliliklar
Write-Host "`n[1/3] Bagimliliklar aliniyor (flutter pub get)..." -ForegroundColor Yellow
flutter pub get
if ($LASTEXITCODE -ne 0) {
    Write-Host "[HATA] flutter pub get basarisiz oldu!" -ForegroundColor Red
    Exit 1
}

# 2. Release Derleme
Write-Host "`n[2/3] Windows Release derleniyor (flutter build windows --release)..." -ForegroundColor Yellow
flutter build windows --release
if ($LASTEXITCODE -ne 0) {
    Write-Host "[HATA] Flutter Windows derlemesi basarisiz oldu!" -ForegroundColor Red
    Exit 1
}

# 3. Inno Setup Compiler (ISCC) Arama
Write-Host "`n[3/3] Inno Setup ile Setup EXE paketi olusturuluyor..." -ForegroundColor Yellow

$isccPaths = @(
    "iscc",
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
)

$isccExe = $null
foreach ($path in $isccPaths) {
    if (Get-Command $path -ErrorAction SilentlyContinue) {
        $isccExe = $path
        break
    }
    if (Test-Path $path) {
        $isccExe = $path
        break
    }
}

if (-not $isccExe) {
    Write-Host "[BILGI] Inno Setup 6 bulunamadi, winget ile otomatik kuruluyor..." -ForegroundColor Yellow
    winget install JRSoftware.InnoSetup -e --silent --accept-source-agreements --accept-package-agreements
    $isccExe = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
}

if (Test-Path $isccExe) {
    $issFile = "$scriptDir\GhostChat_Setup.iss"
    Write-Host "[CALISTIRILIYOR] $isccExe `"$issFile`"" -ForegroundColor Cyan
    & $isccExe "$issFile"
    
    $distDir = Resolve-Path "$projectRoot\dist"
    Write-Host "`n=====================================================" -ForegroundColor Green
    Write-Host " [BASARILI] Windows Kurulum EXE'si Hazirlandi!       " -ForegroundColor Green
    Write-Host " Konum: $distDir\GhostChat_Setup_x64.exe             " -ForegroundColor Green
    Write-Host "=====================================================" -ForegroundColor Green
} else {
    Write-Host "`n[DIKKAT] Inno Setup henuz yuklenmedi veya PATH'e eklenmedi." -ForegroundColor Yellow
    Write-Host "Lutfen https://jrsoftware.org/isdl.php adresinden Inno Setup indirip kurun," -ForegroundColor Yellow
    Write-Host "ardindan bu scripti tekrar calistirin veya 'GhostChat_Setup.iss' dosyasina sag tiklayip 'Compile' secin." -ForegroundColor Yellow
}
