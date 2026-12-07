<#
.SYNOPSIS
  Ghost Chat Windows Release EXE derler, opsiyonel Authenticode (.pfx) ile dijital imzalar
  ve Inno Setup ile tek dosya kurulum paketi (GhostChat_Setup_v4.1.0_x64.exe) üretir.
.EXAMPLE
  .\deploy\windows-installer\build_and_sign.ps1
  .\deploy\windows-installer\build_and_sign.ps1 -PfxPath C:\certs\ghost.pfx -PfxPassword $env:CERT_PASS
#>
param(
  [string]$PfxPath = '',
  [string]$PfxPassword = '',
  [string]$TimestampUrl = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$flutterDir = Join-Path $repoRoot 'ghost_chat'
$releaseDir = Join-Path $flutterDir 'build\windows\x64\runner\Release'
$exePath = Join-Path $releaseDir 'ghost_chat.exe'

Write-Host '1/3 Flutter Windows Release derleniyor...' -ForegroundColor Cyan
Push-Location $flutterDir
try {
  flutter pub get
  flutter build windows --release
} finally {
  Pop-Location
}

if (-not (Test-Path $exePath)) {
  throw "Release EXE bulunamadi: $exePath"
}

if ($PfxPath -and (Test-Path $PfxPath)) {
  Write-Host '2/3 Authenticode dijital imza uygulaniyor...' -ForegroundColor Cyan
  $signtool = Get-Command signtool.exe -ErrorAction SilentlyContinue
  if (-not $signtool) {
    throw 'signtool.exe bulunamadi (Windows SDK kurulu olmali).'
  }
  & $signtool.Source sign /fd SHA256 /f $PfxPath /p $PfxPassword /tr $TimestampUrl /td SHA256 $exePath
} else {
  Write-Host '2/3 Sertifika belirtilmedi (-PfxPath); imzasiz release paketlenecek.' -ForegroundColor Yellow
}

$iscc = Get-Command iscc.exe -ErrorAction SilentlyContinue
if ($iscc) {
  Write-Host '3/3 Inno Setup kurulum paketi uretiliyor...' -ForegroundColor Cyan
  & $iscc.Source (Join-Path $PSScriptRoot 'ghost_chat_setup.iss')
} else {
  Write-Host '3/3 Inno Setup (iscc.exe) kurulu degil. Portable klasor hazir:' $releaseDir -ForegroundColor Yellow
}
