/**
 * Firebase Authentication Middleware
 * 
 * Verifies Firebase ID tokens from the Authorization header.
 * Protects sensitive endpoints from unauthorized access.
 * 
 * Security features:
 * - Validates token signature and expiration
 * - Checks token against Firebase Auth system
 * - Attaches decoded user data (uid) to req.user
 * 
 * Usage: Apply to endpoints requiring authenticated users
 * Example: app.post('/create-payment', authMiddleware, handler)
 */

const admin = require('firebase-admin');

/**
 * Verify Firebase ID token and authenticate request
 * 
 * Expected header format: Authorization: Bearer <firebase-id-token>
 * 
 * @param {Object} req - Express request object
 * @param {Object} res - Express response object
 * @param {Function} next - Express next middleware function
 * 
 * Returns 401 if:
 * - Authorization header is missing
 * - Token format is invalid (not Bearer <token>)
 * - Token verification fails (expired, invalid signature, revoked)
 * - Firebase Admin SDK is not initialized
 */
async function authMiddleware(req, res, next) {
  try {
    // Check if Firebase Admin is initialized
    if (admin.apps.length === 0) {
      console.error('🔒 Auth middleware: Firebase Admin SDK not initialized');
      return res.status(500).json({ 
        success: false,
        error: 'Server authentication not configured' 
      });
    }

    // Extract Authorization header
    const authHeader = req.headers.authorization;
    
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ 
        success: false,
        error: 'Authorization token required. Format: Bearer <token>' 
      });
    }

    // Extract token (remove "Bearer " prefix)
    const idToken = authHeader.split('Bearer ')[1];
    
    if (!idToken) {
      return res.status(401).json({ 
        success: false,
        error: 'Invalid authorization format' 
      });
    }

    // Verify token with Firebase
    // This checks:
    // - Token signature (signed by Firebase)
    // - Expiration time
    // - Token revocation status
    // - Issuer and audience claims
    const decodedToken = await admin.auth().verifyIdToken(idToken);
    
    // Attach user info to request object for downstream handlers
    req.user = {
      uid: decodedToken.uid,
      email: decodedToken.email,
      email_verified: decodedToken.email_verified
    };

    console.log('✅ Auth middleware: User authenticated -', req.user.uid);
    next();

  } catch (error) {
    console.error('🔒 Auth middleware error:', error.message);
    
    // Specific error messages for different failure scenarios
    if (error.code === 'auth/id-token-expired') {
      return res.status(401).json({ 
        success: false,
        error: 'Token expired. Please sign in again.' 
      });
    }
    
    if (error.code === 'auth/id-token-revoked') {
      return res.status(401).json({ 
        success: false,
        error: 'Token revoked. Please sign in again.' 
      });
    }
    
    if (error.code === 'auth/argument-error') {
      return res.status(401).json({ 
        success: false,
        error: 'Invalid token format' 
      });
    }
    
    // Generic authentication failure
    return res.status(401).json({ 
      success: false,
      error: 'Authentication failed',
      details: process.env.NODE_ENV === 'development' ? error.message : undefined
    });
  }
}

module.exports = authMiddleware;
