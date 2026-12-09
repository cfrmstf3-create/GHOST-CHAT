[CmdletBinding()]
param(
  [string]$TargetUrl = 'http://127.0.0.1:3000'
)

$ErrorActionPreference = 'Stop'
$target = [uri]$TargetUrl
if ($target.Scheme -ne 'http' -or $target.Host -notin @('127.0.0.1', 'localhost', '::1')) {
  throw 'Bu yerel baseline çalıştırıcısı yalnızca HTTP loopback hedeflerini kabul eder.'
}

$zap = Join-Path $env:ProgramFiles 'ZAP\Zed Attack Proxy\zap.bat'
if (-not (Test-Path -LiteralPath $zap)) {
  throw 'OWASP ZAP bulunamadı. Resmî Windows kurulumu: winget install --exact --id ZAP.ZAP'
}
$java = Get-Command java -ErrorAction SilentlyContinue
if (-not $java) {
  $javaExe = Get-ChildItem (Join-Path $env:ProgramFiles 'Eclipse Adoptium') -Recurse -File -Filter java.exe -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
  if (-not $javaExe) { throw 'OWASP ZAP için Java 17+ bulunamadı.' }
  $env:PATH = "$(Split-Path -Parent $javaExe);$env:PATH"
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$outDir = Join-Path $repoRoot "tests\security\results\$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
$zapHome = Join-Path $outDir 'zap-home'
$planPath = Join-Path $outDir 'zap-plan.yaml'
$reportDir = $outDir.Replace('\', '/')

$plan = @"
env:
  contexts:
    - name: Ghost Chat local backend
      urls:
        - "$TargetUrl"
  parameters:
    failOnError: true
    failOnWarning: false
    progressToStdout: true
jobs:
  - type: spider
    parameters:
      url: "$TargetUrl"
      maxDuration: 2
      maxDepth: 3
  - type: passiveScan-wait
    parameters:
      maxDuration: 2
  - type: report
    parameters:
      template: traditional-html
      reportDir: "$reportDir"
      reportFile: zap-baseline.html
      reportTitle: Ghost Chat Local Backend — ZAP Baseline
      reportDescription: Passive baseline scan; not a penetration-test certification.
      displayReport: false
  - type: report
    parameters:
      template: traditional-json
      reportDir: "$reportDir"
      reportFile: zap-baseline.json
      reportTitle: Ghost Chat Local Backend — ZAP Baseline
      reportDescription: Passive baseline scan; not a penetration-test certification.
      displayReport: false
"@

Set-Content -LiteralPath $planPath -Value $plan -Encoding utf8NoBOM
Write-Host "Starting OWASP ZAP passive baseline against $TargetUrl"
Push-Location -LiteralPath (Split-Path -Parent $zap)
try {
  & $zap -dir $zapHome -cmd -autorun $planPath -silent 2>&1 | Tee-Object -FilePath (Join-Path $outDir 'zap-console.log')
  $zapExitCode = $LASTEXITCODE
} finally {
  Pop-Location
}
$hashLines = Get-ChildItem -LiteralPath $outDir -File |
  Where-Object { $_.Name -ne 'SHA256SUMS.txt' } |
  ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower())  $($_.Name)" }
$hashLines | Set-Content -LiteralPath (Join-Path $outDir 'SHA256SUMS.txt') -Encoding utf8NoBOM

Write-Host "ZAP scan evidence saved: $outDir"
if ($zapExitCode -notin @(0, 2)) {
  throw "ZAP exited with code $zapExitCode. Review the report and console log."
}
