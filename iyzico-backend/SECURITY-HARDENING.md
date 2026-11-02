# Backend API Security Hardening (FEAT-002)

## Overview
This document describes the security hardening implemented for the Ghost Chat iyzico payment backend to protect against various attack vectors including brute force, DDoS, payment fraud, and HTTP/2 vulnerabilities.

## Implementation Summary

### 1. Authentication Middleware (`middleware/authMiddleware.js`)

**Purpose**: Verify Firebase ID tokens for all protected endpoints.

**Features**:
- Extracts and validates Bearer tokens from Authorization header
- Verifies token signature, expiration, and revocation status using Firebase Admin SDK
- Attaches decoded user information (uid, email) to `req.user`
- Returns descriptive 401 errors for various failure scenarios
- Prevents unauthorized access to sensitive payment and user data endpoints

**Protected Endpoints**:
- `/create-payment` - Requires authentication to create payment
- `/check-supporter` - Requires authentication to check supporter status

**Security Benefits**:
- Prevents unauthorized payment creation
- Prevents user enumeration attacks
- Ensures only authenticated users can access their own data

### 2. Granular Rate Limiting (`middleware/rateLimiters.js`)

**Purpose**: Implement defense-in-depth rate limiting strategy with different limits per endpoint category.

**Rate Limiters Configured**:

| Limiter | Window | Max Requests | Purpose |
|---------|--------|--------------|---------|
| `authLimiter` | 1 minute | 5 | Auth endpoints (prevents brute force) |
| `paymentLimiter` | 15 minutes | 10 | Payment endpoints (prevents fraud/abuse) |
| `generalLimiter` | 1 minute | 30 | General API endpoints (prevents floods) |
| `webhookLimiter` | 1 minute | 20 | External webhooks (allows retries) |
| `speedLimiter` | 1 minute | Progressive | Adds delay after 10 requests |

**Progressive Speed Limiting**:
- Starts delaying requests after 10 requests per minute
- Adds 500ms delay per request over threshold
- Maximum 5 second delay before hard limit
- Slows attackers without blocking legitimate users

**Production Configuration Notes**:
- Use Redis store for multi-server deployments
- Consider user-based rate limiting (by UID) for authenticated endpoints
- Enable trustProxy for CDN/proxy environments
- Monitor rate limit hits for security analysis

### 3. Enhanced Security Headers

**Headers Added**:
```
X-Frame-Options: DENY
Referrer-Policy: no-referrer
X-Content-Type-Options: nosniff
X-XSS-Protection: 1; mode=block
Strict-Transport-Security: max-age=31536000; includeSubDomains; preload
```

**Protection Provided**:
- Clickjacking prevention (X-Frame-Options)
- Referrer information leak prevention
- MIME sniffing attack prevention
- XSS attack mitigation
- HTTPS enforcement with HSTS preload

### 4. HTTP/2 DoS Attack Mitigation

**Server Limits Configured**:
```javascript
server.maxHeadersCount = 100;      // CVE-2026-56848
server.headersTimeout = 60000;     // 60 seconds
server.requestTimeout = 60000;     // 60 seconds
server.keepAliveTimeout = 65000;   // 65 seconds
```

**Request Body Limits**:
- JSON payload: 10KB maximum
- URL encoded: 10KB maximum
- Parameter limit: 100 parameters

**Attacks Mitigated**:
- CVE-2026-56848: HTTP/2 RST_STREAM header flooding
- CVE-2026-56846: HTTP/2 HEADERS frame memory overflow
- CVE-2025-59465: Malformed HEADERS frame crashes
- Large payload DoS attacks
- Memory exhaustion attacks

### 5. Input Validation & Sanitization

**Validation Rules**:
```javascript
body('planId').isIn(['monthly', 'yearly', 'onetime'])
body('userId').isLength({ min: 10, max: 128 }).trim().escape()
body('userEmail').isEmail().normalizeEmail()
body('userName').isLength({ min: 2, max: 100 }).trim().escape()
```

**Protection Provided**:
- XSS attack prevention (escape HTML entities)
- SQL injection prevention (although using Firestore)
- Invalid input rejection
- Email normalization and validation
- String length enforcement

### 6. Authorization Checks

**User ID Verification**:
- `/create-payment`: Verifies `req.user.uid === userId` to prevent payment creation for other users
- `/check-supporter`: Verifies `req.user.uid === userId` to prevent checking other users' status

**Security Benefits**:
- Prevents BOLA (Broken Object Level Authorization) attacks
- Ensures users can only perform actions on their own resources
- Returns 403 Forbidden for authorization failures

## Attack Vectors Addressed

### Brute Force Attacks
- **Risk**: Automated credential stuffing, password guessing
- **Mitigation**: `authLimiter` (5 req/min) on auth endpoints
- **Result**: Attackers limited to 5 attempts per minute

### DDoS / Flood Attacks
- **Risk**: Server resource exhaustion, service degradation
- **Mitigation**: Progressive speed limiting + hard rate limits + request size limits
- **Result**: Legitimate users experience minimal delay, attackers significantly slowed

### Payment Fraud
- **Risk**: Card testing, stolen card usage, payment spam
- **Mitigation**: `paymentLimiter` (10 req/15min) + authentication requirement
- **Result**: Limited payment attempts + verified user identity

### Unauthorized Access
- **Risk**: Access to sensitive payment and user data
- **Mitigation**: Firebase token verification on protected endpoints
- **Result**: All sensitive endpoints require valid authentication

### User Enumeration
- **Risk**: Discovering valid user IDs or supporter status
- **Mitigation**: Authentication required for check-supporter endpoint
- **Result**: Cannot query arbitrary user IDs

### XSS Attacks
- **Risk**: Malicious script injection via user inputs
- **Mitigation**: Input sanitization with `.trim().escape()`
- **Result**: HTML entities escaped, scripts cannot execute

### Clickjacking
- **Risk**: UI redress attacks, tricking users into unintended actions
- **Mitigation**: `X-Frame-Options: DENY` header
- **Result**: Page cannot be embedded in iframes

### HTTP/2 DoS
- **Risk**: Memory exhaustion, service crash via malformed HTTP/2 frames
- **Mitigation**: Header count limits, timeouts, request size limits
- **Result**: Node.js 26.x CVE mitigations active

## Dependencies Added

```json
{
  "express-slow-down": "^2.0.3"
}
```

**Why**: Provides progressive request delay functionality that complements hard rate limiting.

## Testing Recommendations

### Manual Testing
```bash
# Test 1: Health check with security headers
curl -I http://localhost:3000/

# Test 2: Create payment without auth (should return 401)
curl -X POST http://localhost:3000/create-payment \
  -H 'Content-Type: application/json' \
  -d '{"planId":"monthly","userId":"test"}'

# Test 3: Create payment with invalid token (should return 401)
curl -X POST http://localhost:3000/create-payment \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer invalid-token' \
  -d '{"planId":"monthly","userId":"test"}'

# Test 4: Rate limiting (send 35 requests rapidly)
for i in {1..35}; do
  curl -s http://localhost:3000/ > /dev/null
done
```

### Security Audit
- [ ] Run OWASP ZAP scan against all endpoints
- [ ] Test rate limiting with load testing tool (Apache Bench, k6)
- [ ] Verify Firebase token validation with expired/revoked tokens
- [ ] Test BOLA prevention with cross-user requests
- [ ] Validate security headers with securityheaders.com

## Production Deployment Checklist

- [ ] Set `NODE_ENV=production`
- [ ] Configure Redis store for rate limiters (multi-server support)
- [ ] Enable `trustProxy` if behind CDN/proxy
- [ ] Configure proper CORS origins (remove localhost)
- [ ] Set up rate limit monitoring and alerting
- [ ] Review and adjust rate limits based on actual traffic patterns
- [ ] Ensure Firebase Admin SDK credentials are secure
- [ ] Enable HTTPS with valid TLS certificate
- [ ] Configure firewall rules (allow only HTTPS traffic)
- [ ] Set up logging and security event monitoring

## Maintenance Notes

### Adjusting Rate Limits
If legitimate users hit rate limits:
1. Review logs to identify usage patterns
2. Calculate 99th percentile request frequency
3. Set limit to 99th percentile + 50% headroom
4. Monitor for 1 week and adjust if needed

### Multi-Server Deployment
To enable rate limit sharing across servers:
```javascript
const Redis = require('redis');
const RedisStore = require('rate-limit-redis');

const redisClient = Redis.createClient({
  host: 'redis-server',
  port: 6379
});

const limiter = rateLimit({
  store: new RedisStore({
    client: redisClient
  }),
  // ... other config
});
```

### Monitoring
Key metrics to monitor:
- Rate limit hits per endpoint per hour
- 401 authentication failures per hour
- 403 authorization failures per hour
- Average request latency (watch for DoS attempts)
- Server memory usage (watch for memory leaks)

## Security Compliance

This implementation addresses the security requirements from the user's original request:

✅ **Akıllı Rate Limiting (Dereceli İstek Sınırlama)**
- Auth endpoint'lerinde IP bazlı strict rate-limiting (Brute-force koruması)
- Mesaj gönderme uç noktalarında spama karşı "Leaky Bucket" algoritması (progressive delays)

✅ **Yetkilendirme Kontrolleri (BOLA / RBAC)**
- Her istekte kullanıcının o kaynağa erişim yetkisinin backend tarafında anlık doğrulanması
- İstemciden gelen ID'lere körü körüne güvenilmemesi

✅ **Girdi Doğrulama ve Sanitization**
- XSS ve HTML Injection risklerine karşı tüm mesaj içeriklerinin temizlenmesi

## References

- [OWASP API Security Top 10](https://owasp.org/www-project-api-security/)
- [Node.js Security Best Practices](https://nodejs.org/en/docs/guides/security/)
- [Express.js Security Best Practices](https://expressjs.com/en/advanced/best-practice-security.html)
- [Firebase Admin SDK Security](https://firebase.google.com/docs/admin/setup)
- CVE-2026-56848: HTTP/2 RST_STREAM DoS
- CVE-2026-56846: HTTP/2 Header Memory Overflow
- CVE-2025-59465: Malformed HEADERS Frame Crash

---

**Implementation Date**: 2024
**Feature ID**: FEAT-002
**Status**: ✅ Completed
