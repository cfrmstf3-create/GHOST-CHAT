/**
 * Granular Rate Limiting Configuration
 * 
 * Implements defense-in-depth rate limiting strategy:
 * 1. Hard rate limits (express-rate-limit) - block after threshold
 * 2. Progressive delays (express-slow-down) - slow down repeated requests
 * 
 * Protects against:
 * - Brute force attacks on authentication endpoints
 * - DDoS/flood attacks on payment endpoints
 * - Resource exhaustion on general endpoints
 * 
 * Rate limit values are chosen based on:
 * - Expected legitimate usage patterns
 * - Server capacity constraints
 * - Attack mitigation requirements
 */

const rateLimit = require('express-rate-limit');
const slowDown = require('express-slow-down');

/**
 * Auth Endpoints Rate Limiter
 * 
 * For authentication-related endpoints (login, token refresh, password reset)
 * 
 * Strategy: Strict limits to prevent brute force attacks
 * - 5 requests per minute per IP
 * - Prevents credential stuffing and password guessing
 * - Short window ensures attackers cannot retry quickly
 */
const authLimiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 minute window
  max: 5, // Max 5 requests per IP per minute
  message: { 
    success: false,
    error: 'Too many authentication attempts. Please try again in 1 minute.' 
  },
  standardHeaders: true, // Return rate limit info in headers (RateLimit-*)
  legacyHeaders: false, // Disable X-RateLimit-* headers
  // Use IP address for rate limiting (default)
  // In production, consider using req.user.uid for authenticated endpoints
});

/**
 * Payment Endpoints Rate Limiter
 * 
 * For payment creation and processing endpoints
 * 
 * Strategy: Moderate limits to prevent payment fraud and abuse
 * - 10 requests per 15 minutes per IP
 * - Prevents payment spam and card testing attacks
 * - Long enough window to catch distributed attacks
 */
const paymentLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 minute window
  max: 10, // Max 10 payment attempts per IP per 15 minutes
  message: { 
    success: false,
    error: 'Too many payment requests. Please try again later.' 
  },
  standardHeaders: true,
  legacyHeaders: false,
  // Skip rate limiting for successful payments to avoid blocking legitimate users
  skip: (req, res) => res.statusCode < 400,
});

/**
 * General Endpoints Rate Limiter
 * 
 * For health checks, status endpoints, and general API access
 * 
 * Strategy: Generous limits to allow normal usage while preventing floods
 * - 30 requests per minute per IP
 * - Prevents resource exhaustion attacks
 * - High enough for legitimate client polling/refreshing
 */
const generalLimiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 minute window
  max: 30, // Max 30 requests per IP per minute
  message: { 
    success: false,
    error: 'Too many requests. Please slow down.' 
  },
  standardHeaders: true,
  legacyHeaders: false,
});

/**
 * Webhook Rate Limiter
 * 
 * For external webhooks (e.g., payment provider callbacks)
 * 
 * Strategy: Higher limits to accommodate legitimate webhook bursts
 * - 20 requests per minute
 * - Allows for retry mechanisms from webhook providers
 * - Still prevents webhook abuse
 */
const webhookLimiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 minute window
  max: 20, // Max 20 webhook calls per minute
  message: { 
    success: false,
    error: 'Webhook rate limit exceeded.' 
  },
  standardHeaders: true,
  legacyHeaders: false,
});

/**
 * Progressive Speed Limiter
 * 
 * Adds increasing delays to repeated requests (before hard limit is hit)
 * 
 * Strategy: Slow down suspicious behavior without blocking
 * - Start delaying after 10 requests
 * - Add 500ms delay per request after threshold
 * - Max 5 seconds delay before hard limit kicks in
 * 
 * Benefits:
 * - Legitimate users experience minimal impact
 * - Attackers/scrapers are significantly slowed
 * - Reduces false positives (legitimate users not blocked, just slowed)
 */
const speedLimiter = slowDown({
  windowMs: 1 * 60 * 1000, // 1 minute window (matches hard limiters)
  delayAfter: 10, // Start delaying after 10 requests
  delayMs: (hits) => hits * 500, // Add 500ms delay per request over threshold
  maxDelayMs: 5000, // Max 5 second delay
  // Skip delay on successful responses (don't slow down legitimate traffic)
  skipSuccessfulRequests: false,
  skipFailedRequests: false,
});

/**
 * Production Configuration Notes:
 * 
 * 1. For multi-server deployments:
 *    - Use external store (Redis) for rate limit state sharing
 *    - Example: store: new RedisStore({ client: redisClient })
 * 
 * 2. For authenticated endpoints:
 *    - Consider rate limiting by req.user.uid instead of IP
 *    - Example: keyGenerator: (req) => req.user?.uid || req.ip
 * 
 * 3. For CDN/proxy environments:
 *    - Use trustProxy: true in Express
 *    - Ensure X-Forwarded-For headers are validated
 * 
 * 4. Monitoring:
 *    - Log rate limit hits for security analysis
 *    - Alert on sustained rate limit triggers (potential attack)
 * 
 * 5. Adjustment strategy:
 *    - Monitor legitimate usage patterns in production
 *    - Adjust limits based on 99th percentile usage + headroom
 *    - Implement gradual rollback if false positives occur
 */

module.exports = {
  authLimiter,
  paymentLimiter,
  generalLimiter,
  webhookLimiter,
  speedLimiter,
};
