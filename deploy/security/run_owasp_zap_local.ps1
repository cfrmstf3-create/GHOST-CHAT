<#
.SYNOPSIS
  Yerel Docker üzerinde resmi OWASP ZAP güvenlik taraması çalıştırır ve
  HTML + JSON + SHA-256 doğrulama raporunu reports/owasp-zap/ içine arşivler.
.EXAMPLE
  .\deploy\security\run_owasp_zap_local.ps1 -TargetUrl http://host.docker.internal:3000
#>
param(
  [string]$TargetUrl = 'http://host.docker.internal:3000'
)

$ErrorActionPreference = 'Stop'
$docker = Get-Command docker -ErrorAction SilentlyContinue
if (-not $docker) {
  throw 'Docker kurulu değil. Docker Desktop kurduktan sonra tekrar çalıştırın.'
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$outDir = Join-Path $repoRoot "reports\owasp-zap\$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

Write-Host "🛡️ OWASP ZAP resmi taraması başlatılıyor ($TargetUrl)..." -ForegroundColor Cyan
& docker run --rm -v "${outDir}:/zap/wrk:rw" -t ghcr.io/zaproxy/zaproxy:stable `
  zap-baseline.py -t $TargetUrl -r zap_report.html -J zap_report.json -w zap_report.md -I

Get-ChildItem $outDir -File | ForEach-Object {
  $h = Get-FileHash $_.FullName -Algorithm SHA256
  "$($h.Hash.ToLower())  $($_.Name)"
} | Set-Content (Join-Path $outDir 'SHA256SUMS.txt') -Encoding UTF8

Write-Host "✅ Resmi OWASP ZAP HTML/JSON raporu hazır: $outDir\zap_report.html" -ForegroundColor Green
