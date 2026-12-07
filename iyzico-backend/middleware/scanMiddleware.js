/**
 * File Scanning and Sanitization Middleware
 * 
 * Processes uploaded files after multer:
 * 1. Scans for viruses using ClamAV
 * 2. Sanitizes filename (removes path traversal, limits length)
 * 3. Re-encodes images using sharp (strips EXIF metadata and potential exploits)
 * 
 * Security features:
 * - Virus scanning with ClamAV (rejects infected files)
 * - Filename sanitization (prevents path traversal: ../, ..\)
 * - EXIF metadata stripping (privacy protection)
 * - Image re-encoding (neutralizes image-based exploits)
 * 
 * This middleware should be applied AFTER uploadMiddleware (multer)
 * and BEFORE saving files to storage.
 */

const virusScanService = require('../services/virusScanService');
const sharp = require('sharp');
const path = require('path');

/**
 * Sanitize filename to prevent path traversal and other attacks
 * - Removes path separators (/, \)
 * - Removes parent directory references (..)
 * - Limits length to 100 characters
 * - Preserves extension
 * 
 * @param {string} filename - Original filename
 * @returns {string} - Sanitized filename
 */
function sanitizeFilename(filename) {
  if (!filename) return 'unnamed_file';
  
  // Remove path components
  let safe = path.basename(filename);
  
  // Remove any remaining path traversal attempts
  safe = safe.replace(/\.\./g, '');
  safe = safe.replace(/[\/\\]/g, '');
  
  // Remove control characters and other dangerous chars
  safe = safe.replace(/[\x00-\x1f\x80-\x9f]/g, '');
  safe = safe.replace(/[<>:"|?*]/g, '');
  
  // Limit length (preserve extension)
  if (safe.length > 100) {
    const ext = path.extname(safe);
    const nameWithoutExt = safe.substring(0, safe.length - ext.length);
    safe = nameWithoutExt.substring(0, 100 - ext.length) + ext;
  }
  
  return safe || 'unnamed_file';
}

/**
 * Check if file is an image based on MIME type
 */
function isImage(mimetype) {
  return mimetype && mimetype.startsWith('image/');
}

/**
 * Re-encode image using sharp to strip metadata and neutralize exploits
 * Converts to JPEG/PNG and removes EXIF data
 * 
 * @param {Buffer} buffer - Original image buffer
 * @param {string} mimetype - Original MIME type
 * @returns {Promise<Buffer>} - Re-encoded image buffer
 */
async function sanitizeImage(buffer, mimetype) {
  try {
    // Determine output format (prefer original, fallback to JPEG)
    const isPng = mimetype === 'image/png';
    const isWebp = mimetype === 'image/webp';
    
    let pipeline = sharp(buffer, { failOnError: false });
    
    // Strip all metadata (EXIF, ICC profile, etc.)
    pipeline = pipeline.withMetadata({
      exif: {},
      icc: false,
    });
    
    // Re-encode to specified format
    if (isPng) {
      pipeline = pipeline.png({ quality: 90 });
    } else if (isWebp) {
      pipeline = pipeline.webp({ quality: 90 });
    } else {
      // Default to JPEG for other formats
      pipeline = pipeline.jpeg({ quality: 90 });
    }
    
    const sanitized = await pipeline.toBuffer();
    console.log(`🧹 Image sanitized: ${buffer.length} bytes -> ${sanitized.length} bytes`);
    return sanitized;
  } catch (error) {
    console.error('❌ Image sanitization error:', error.message);
    // On error, reject the file (don't allow unsanitized upload)
    throw new Error('Image processing failed. File may be corrupted or invalid.');
  }
}

/**
 * Scan and sanitize middleware
 * Applies virus scanning and file sanitization
 */
async function scanMiddleware(req, res, next) {
  try {
    // Check if file was uploaded
    if (!req.file) {
      return res.status(400).json({
        success: false,
        error: 'Dosya yüklenmedi',
      });
    }

    const file = req.file;
    console.log(`📦 Processing upload: ${file.originalname} (${file.size} bytes, ${file.mimetype})`);

    // 1. Sanitize filename
    const sanitizedFilename = sanitizeFilename(file.originalname);
    req.file.sanitizedFilename = sanitizedFilename;

    // 2. Virus scan
    const scanResult = await virusScanService.scanBuffer(
      file.buffer,
      file.originalname
    );

    if (!scanResult.isClean) {
      console.error(`🚨 Virus detected in upload: ${sanitizedFilename}`);
      return res.status(422).json({
        success: false,
        error: 'Virüs tespit edildi',
        virus: scanResult.virusName,
      });
    }

    // Log if scanning was skipped
    if (scanResult.skipped) {
      console.warn(`⚠️  Upload proceeding WITHOUT virus scan: ${sanitizedFilename}`);
    }

    // 3. Image sanitization (strip EXIF, re-encode)
    if (isImage(file.mimetype)) {
      try {
        const sanitizedBuffer = await sanitizeImage(file.buffer, file.mimetype);
        req.file.buffer = sanitizedBuffer;
        req.file.size = sanitizedBuffer.length;
        console.log(`✅ Image sanitized: ${sanitizedFilename}`);
      } catch (imageError) {
        return res.status(422).json({
          success: false,
          error: imageError.message,
        });
      }
    }

    // File is clean and sanitized, proceed
    console.log(`✅ File ready for upload: ${sanitizedFilename}`);
    next();
  } catch (error) {
    console.error('❌ Scan middleware error:', error);
    res.status(500).json({
      success: false,
      error: 'Dosya işleme hatası',
      details: process.env.NODE_ENV === 'development' ? error.message : undefined,
    });
  }
}

module.exports = scanMiddleware;
