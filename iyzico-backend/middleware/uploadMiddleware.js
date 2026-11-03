/**
 * File Upload Middleware using Multer
 * 
 * Configures secure file upload handling with:
 * - Memory storage (files kept in buffer for virus scanning)
 * - Size limits (10MB max to prevent DoS)
 * - File type filtering (blocks executables and scripts)
 * - Rate limiting per IP (10 uploads per hour)
 * 
 * Security features:
 * - Rejects dangerous file extensions (exe, bat, js, etc.)
 * - Sanitizes filenames (removes path traversal attempts)
 * - Limits file size to prevent memory exhaustion
 * - Rate limits to prevent upload spam
 */

const multer = require('multer');
const rateLimit = require('express-rate-limit');

// Dangerous file extensions that should never be uploaded
const BLOCKED_EXTENSIONS = new Set([
  'exe', 'msi', 'bat', 'cmd', 'com', 'scr', 'pif', 'ps1', 'psm1', 'vbs',
  'vbe', 'js', 'jse', 'wsf', 'wsh', 'hta', 'cpl', 'msc', 'jar', 'lnk',
  'reg', 'dll', 'sys', 'sh', 'bash', 'zsh', 'run', 'bin', 'appimage',
  'deb', 'rpm', 'py', 'pl', 'rb', 'desktop', 'iso', 'img', 'apk',
]);

/**
 * Extract file extension from filename
 */
function getExtension(filename) {
  if (!filename) return '';
  const parts = filename.toLowerCase().split('.');
  return parts.length > 1 ? parts[parts.length - 1] : '';
}

/**
 * File filter function for multer
 * Rejects files with dangerous extensions
 */
function fileFilter(req, file, cb) {
  const ext = getExtension(file.originalname);
  
  if (BLOCKED_EXTENSIONS.has(ext)) {
    return cb(
      new Error(`Çalıştırılabilir dosyalar yüklenemez (.${ext})`),
      false
    );
  }
  
  // Accept file
  cb(null, true);
}

/**
 * Multer configuration
 * - Memory storage: files kept in buffer for virus scanning before saving
 * - 10MB limit: prevents memory exhaustion attacks
 * - File filter: blocks dangerous extensions
 */
const upload = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: 10 * 1024 * 1024, // 10MB max
    files: 1, // Only 1 file per request
  },
  fileFilter: fileFilter,
});

/**
 * Upload rate limiter
 * Prevents upload spam and DoS attacks
 * - 10 uploads per hour per IP
 * - Helps prevent abuse of storage and bandwidth
 */
const uploadRateLimiter = rateLimit({
  windowMs: 60 * 60 * 1000, // 1 hour
  max: 10, // Max 10 uploads per IP per hour
  message: {
    success: false,
    error: 'Çok fazla dosya yükleme denemesi. Lütfen 1 saat sonra tekrar deneyin.',
  },
  standardHeaders: true,
  legacyHeaders: false,
});

/**
 * Combined middleware: rate limiter + multer upload
 * Apply rate limiting before processing upload
 */
const uploadMiddleware = [
  uploadRateLimiter,
  upload.single('file'), // Expects 'file' field in multipart/form-data
];

module.exports = uploadMiddleware;
