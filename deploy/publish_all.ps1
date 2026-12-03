# ============================================================================
# Ghost Chat — Tek Komutla Test + APK + Web + Firebase Hosting + GitHub Push
# Kullanım: PowerShell'de proje kök klasöründen çalıştırın:
#   .\deploy\publish_all.ps1 -RepoUrl "https://github.com/KULLANICI/GHOST-CHAT.git"
# ============================================================================
param(
    [string]$RepoUrl = "",
    [string]$CommitMessage = "feat: MSSQL hybrid DB, search/call fixes, Telegram/WhatsApp security & KVKK compliance",
    [switch]$SkipApk,
    [switch]$SkipWebDeploy,
    [switch]$SkipGitPush
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot

function Require-Tool([string]$name, [string]$hint) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        throw "'$name' bulunamadı. Lütfen kurun: $hint"
    }
}

Write-Host "=== 1. Backend Testleri (iyzico-backend) ===" -ForegroundColor Cyan
Require-Tool "node" "https://nodejs.org/"
Require-Tool "npm" "https://nodejs.org/"
Push-Location "$Root\iyzico-backend"
npm install
npm test
Pop-Location

Write-Host "=== 2. Flutter Analiz ve Testler ===" -ForegroundColor Cyan
Require-Tool "flutter" "https://docs.flutter.dev/get-started/install/windows"
Push-Location "$Root\ghost_chat"
flutter pub get
flutter analyze
flutter test

if (-not $SkipApk) {
    Write-Host "=== 3. Android Release APK Derleniyor ===" -ForegroundColor Cyan
    flutter build apk --release
    Write-Host "APK hazır: $Root\ghost_chat\build\app\outputs\flutter-apk\app-release.apk" -ForegroundColor Green
}

if (-not $SkipWebDeploy) {
    Write-Host "=== 4. Flutter Web Derleniyor & Firebase Hosting'e Gönderiliyor ===" -ForegroundColor Cyan
    flutter build web --release
    if (Get-Command "firebase" -ErrorAction SilentlyContinue) {
        firebase deploy --only hosting
    } else {
        Write-Warning "'firebase' CLI yüklü değil (npm install -g firebase-tools). Web çıktısı hazır: $Root\ghost_chat\build\web"
    }
}
Pop-Location

if (-not $SkipGitPush) {
    Write-Host "=== 5. GitHub Güncelleniyor ===" -ForegroundColor Cyan
    Require-Tool "git" "https://git-scm.com/download/win"
    Push-Location $Root
    if (-not (Test-Path ".git")) {
        git init
        git branch -M main
        if ($RepoUrl) {
            git remote add origin $RepoUrl
        } else {
            Write-Warning "Bu klasörde .git yok ve -RepoUrl verilmedi. Uzak depo eklemek için: git remote add origin <URL>"
        }
    }
    git add -A
    git commit -m $CommitMessage
    if ((git remote) -contains "origin") {
        git push -u origin main
    }
    Pop-Location
}

Write-Host "=== TAMAMLANDI ===" -ForegroundColor Green
