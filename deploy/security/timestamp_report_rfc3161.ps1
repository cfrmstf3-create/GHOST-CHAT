<#
.SYNOPSIS
  Herhangi bir PDF/ZIP/rapor dosyasını RFC 3161 Zaman Damgası Otoritesi (TSA) ile
  kriptografik olarak damgalar (.tsq + .tsr üretir).
  Varsayılan: FreeTSA (ücretsiz, üçüncü taraf doğrulanabilir).
  5070 sayılı Kanun için TÜBİTAK Kamu SM: -TsaUrl http://zd.kamusm.gov.tr -Username <id> -Password <pass>
.EXAMPLE
  .\deploy\security\timestamp_report_rfc3161.ps1 -FilePath .\tests\load\results\20261204_133208\GhostChat_Resmi_k6_Stres_Testi_Raporu.pdf
#>
param(
  [Parameter(Mandatory = $true)]
  [string]$FilePath,
  [string]$TsaUrl = 'https://freetsa.org/tsr',
  [string]$Username = '',
  [string]$Password = ''
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $FilePath)) {
  throw "Dosya bulunamadı: $FilePath"
}

$openssl = (Get-Command openssl -ErrorAction SilentlyContinue).Source
if (-not $openssl) {
  $ghOpenssl = 'C:\Users\PC\AppData\Local\GitHubDesktop\app-3.7.1\resources\app\git\usr\bin\openssl.exe'
  if (Test-Path $ghOpenssl) { $openssl = $ghOpenssl }
}
if (-not $openssl) {
  throw 'openssl bulunamadı.'
}

$fullPath = (Resolve-Path $FilePath).Path
$tsqPath = "$fullPath.tsq"
$tsrPath = "$fullPath.tsr"

Write-Host "🔐 RFC 3161 zaman damgası isteği (TSQ) oluşturuluyor..." -ForegroundColor Cyan
& $openssl ts -query -data $fullPath -no_nonce -sha256 -cert -out $tsqPath
if ($LASTEXITCODE -ne 0) { throw "openssl ts -query başarısız ($LASTEXITCODE)" }

Write-Host "🌐 Zaman Damgası Otoritesine (TSA) gönderiliyor: $TsaUrl" -ForegroundColor Cyan
$curlArgs = @(
  '-sS', '--fail',
  '-H', 'Content-Type: application/timestamp-query',
  '--data-binary', "@$tsqPath",
  '-o', $tsrPath
)
if ($Username -and $Password) {
  $curlArgs += @('-u', "${Username}:${Password}")
}
$curlArgs += $TsaUrl

& curl.exe @curlArgs
if ($LASTEXITCODE -ne 0) { throw "TSA sunucusundan yanıt alınamadı ($LASTEXITCODE)" }

Write-Host "✅ RFC 3161 Zaman Damgası (TSR) alındı: $tsrPath" -ForegroundColor Green
& $openssl ts -reply -in $tsrPath -text | Select-String -Pattern 'Status:|Time stamp:|TSA:|Hash Algorithm:'
