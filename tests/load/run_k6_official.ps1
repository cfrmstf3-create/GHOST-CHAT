<#
.SYNOPSIS
  Resmi Grafana k6 stres testini çalıştırır, ham JSON/HTML raporlarını zaman damgalı
  klasöre arşivler ve denetim kanıtı için SHA256SUMS.txt üretir.
.EXAMPLE
  .\tests\load\run_k6_official.ps1 -Profile smoke -BaseUrl http://127.0.0.1:3000
  .\tests\load\run_k6_official.ps1 -Profile breakpoint -BaseUrl https://your-vps.example.com
#>
param(
  [ValidateSet('smoke', 'stress', 'breakpoint')]
  [string]$Profile = 'smoke',
  [string]$BaseUrl = 'http://127.0.0.1:3000',
  [string]$PrometheusRwUrl = ''
)

$ErrorActionPreference = 'Stop'
$k6 = Get-Command k6 -ErrorAction SilentlyContinue
if (-not $k6) {
  Write-Host 'Grafana k6 bulunamadı, winget ile kuruluyor...' -ForegroundColor Yellow
  winget install -e --id GrafanaLabs.k6 --accept-package-agreements --accept-source-agreements
  $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  $k6 = Get-Command k6 -ErrorAction Stop
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$outDir = Join-Path $repoRoot "tests\load\results\$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$env:BASE_URL = $BaseUrl
$env:PROFILE = $Profile
$env:OUT_DIR = $outDir.Replace('\', '/')

$argsList = @(
  'run',
  '--out', "json=$outDir\k6_raw_metrics.json"
)
if ($PrometheusRwUrl) {
  $env:K6_PROMETHEUS_RW_SERVER_URL = $PrometheusRwUrl
  $argsList += @('--out', 'experimental-prometheus-rw')
}
$argsList += (Join-Path $PSScriptRoot 'k6_ghost_chat_stress.js')

Write-Host "🚀 Resmi k6 testi başlıyor (Profil: $Profile, Hedef: $BaseUrl)..." -ForegroundColor Cyan
& $k6.Source @argsList 2>&1 | Tee-Object -FilePath (Join-Path $outDir 'console.log')

# Değişmezlik kanıtı (SHA-256 özet dosyası)
$hashLines = Get-ChildItem $outDir -File | Where-Object { $_.Name -ne 'SHA256SUMS.txt' } | ForEach-Object {
  $h = Get-FileHash $_.FullName -Algorithm SHA256
  "$($h.Hash.ToLower())  $($_.Name)"
}
$hashLines | Set-Content (Join-Path $outDir 'SHA256SUMS.txt') -Encoding UTF8

Write-Host "✅ Resmi kanıt paketi arşivlendi: $outDir" -ForegroundColor Green
