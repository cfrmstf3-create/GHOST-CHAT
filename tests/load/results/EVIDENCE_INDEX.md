# Ghost Chat test evidence — 2026-12-04

This index links to outputs produced by the named tools during local runs. The JSON summaries and console logs are the primary run artifacts; the HTML and SVG are convenience summaries generated from those results. SHA-256 files let a recipient check whether copied files changed after hashing. They do not prove independent review or certify the application.

## Latest 1,000+ VU stress run

- Tool: Grafana k6 OSS 2.4.0, local execution on this workstation.
- Target: `http://127.0.0.1:3000` (local backend; not a production or public staging test).
- Profile: stress, configured for up to 1,100 VUs to capture an observed peak over 1,000.
- Observed peak: 1,097 VUs; 362,757 HTTP requests; HTTP failure rate 0%; P95 1.55 ms; P99 3.56 ms; WebSocket handshake success 100% (3,907 samples).
- k6 thresholds: HTTP failures `<1%`, P95 `<200 ms`, P99 `<500 ms`, WebSocket handshakes `>95%`; all reported `ok: true`.
- Scope: `/health`, sampled `/metrics`, and sampled WebSocket handshake. No Firebase token was supplied, so WebSocket application authentication was not tested. This is not the authenticated message flow, audio media, file storage, or payment test.
- Result folder: `20261204_151606/` (`k6_summary.json`, `console.log`, `k6_report.html`, `SHA256SUMS.txt`, and local badge).

## Related prior runs

- `flow_auth_20261204/`: refreshed 1 VU local Auth Emulator + backend flow: 6 iterations, 30 HTTP requests, 36/36 checks, 0% HTTP failures, message flow 6/6 and WebSocket auth 2/2. Functional flow thresholds passed; P95 ~5.017 s and no latency threshold was configured, so this is not a performance pass. Includes the full Flutter test log (197/197 pass), analysis/result note, provider tool versions, and SHA-256 hashes.
- `20261204_145516/`: 50 VU smoke run passed (recorded summary).
- `20261204_150237/`: 1 VU Firebase Auth Emulator message flow passed (recorded summary).
- `20261204_143042/`: earlier 1,000-target run failed; retained as historical evidence and not overwritten.
- `zap_20261204_144414/`: local OWASP ZAP baseline scan output; a baseline scan report, not a certification.

## Claims and provenance

The JSON summary and k6 console output are emitted by Grafana k6. OWASP ZAP produced its own scan artifacts in the ZAP folder. This repository's HTML/SVG/index are convenience files based on those tool outputs. No third-party certification, accredited performance certificate, Grafana badge, or independent attestation is claimed here.

`*` “PASS” means only that this local k6 run exited successfully and its configured thresholds passed for the stated scope and target. It is not a guarantee of production capacity or application-wide quality.
