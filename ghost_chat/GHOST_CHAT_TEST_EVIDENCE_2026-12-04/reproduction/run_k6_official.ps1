<#
.SYNOPSIS
  Resmi Grafana k6 stres testini çalıştırır, ham JSON/HTML raporlarını zaman damgalı
  klasöre arşivler ve denetim kanıtı için SHA256SUMS.txt üretir.
.EXAMPLE
  .\tests\load\run_k6_official.ps1 -Profile smoke -BaseUrl http://127.0.0.1:3000
  $env:K6_TARGET_AUTHORIZED='true'
  .\tests\load\run_k6_official.ps1 -Profile breakpoint -BaseUrl https://staging.example.com
#>
param(
  [ValidateSet('smoke', 'stress', 'breakpoint', 'flow')]
  [string]$Profile = 'smoke',
  [string]$BaseUrl = 'http://127.0.0.1:3000',
  [string]$PrometheusRwUrl = '',
  [switch]$CaptureRawMetrics,
  [switch]$ConfirmAuthorizedTarget
)

$ErrorActionPreference = 'Stop'
$k6 = Get-Command k6 -ErrorAction SilentlyContinue
if (-not $k6) {
  $installedK6 = Join-Path $env:ProgramFiles 'k6\k6.exe'
  if (Test-Path -LiteralPath $installedK6) {
    $k6 = [pscustomobject]@{ Source = $installedK6 }
  } else {
    throw 'Grafana k6 CLI bulunamadı. Önce https://grafana.com/docs/k6/latest/set-up/install-k6/ adresindeki resmi kurulum yönergesini izleyin.'
  }
}

if ($Profile -in @('stress', 'breakpoint')) {
  $hostName = ([uri]$BaseUrl).Host
  $isLocal = $hostName -in @('localhost', '127.0.0.1', '::1')
  if (-not $isLocal -and -not $ConfirmAuthorizedTarget -and $env:K6_TARGET_AUTHORIZED -ne 'true') {
    throw 'Yük testi hedefi doğrulanmadı. Yalnızca size ait izinli bir hedef kullanın; ardından -ConfirmAuthorizedTarget verin veya K6_TARGET_AUTHORIZED=true ayarlayın.'
  }
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$outDir = Join-Path $repoRoot "tests\load\results\$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$env:BASE_URL = $BaseUrl
$env:PROFILE = $Profile
$env:OUT_DIR = $outDir.Replace('\', '/')

$argsList = @('run')
# Full event streams can grow to gigabytes at 1,000 VUs. Preserve k6's native
# summary, HTML report, console output, and hashes by default; opt in to raw.
if ($CaptureRawMetrics) {
  $argsList += @('--out', "json=$outDir\k6_raw_metrics.json")
}
if ($PrometheusRwUrl) {
  $env:K6_PROMETHEUS_RW_SERVER_URL = $PrometheusRwUrl
  $argsList += @('--out', 'experimental-prometheus-rw')
}
$argsList += (Join-Path $PSScriptRoot 'k6_ghost_chat_stress.js')

Write-Host "Grafana k6 testi başlıyor (Profil: $Profile, Hedef: $BaseUrl). Bu araç akreditasyon/sertifika vermez." -ForegroundColor Cyan
& $k6.Source @argsList 2>&1 | Tee-Object -FilePath (Join-Path $outDir 'console.log')
$k6ExitCode = $LASTEXITCODE

# Değişmezlik kanıtı (SHA-256 özet dosyası)
$hashLines = Get-ChildItem $outDir -File | Where-Object { $_.Name -ne 'SHA256SUMS.txt' } | ForEach-Object {
  $h = Get-FileHash $_.FullName -Algorithm SHA256
  "$($h.Hash.ToLower())  $($_.Name)"
}
$hashLines | Set-Content (Join-Path $outDir 'SHA256SUMS.txt') -Encoding UTF8

Write-Host "Test kanıt dosyaları SHA-256 ile özetlendi: $outDir" -ForegroundColor Green
if ($k6ExitCode -ne 0) {
  throw "k6 başarısız çıktı koduyla kapandı ($k6ExitCode). Kanıt dosyaları saklandı; rapor başarı sertifikası değildir."
}
