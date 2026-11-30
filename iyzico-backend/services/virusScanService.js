/**
 * Virus Scanning Service using ClamAV
 * 
 * Integrates ClamAV antivirus scanning for uploaded files.
 * Scans file buffers before they are saved to storage.
 * 
 * Features:
 * - Scans files in memory (no temporary file creation)
 * - Returns infected/clean status with virus name
 * - Graceful fallback if ClamAV is unavailable
 * - Logs warnings when scanning is skipped
 * 
 * Requirements:
 * - ClamAV daemon (clamd) running on the system
 * - Or clamdscan command-line tool available
 * 
 * Installation (Ubuntu/Debian):
 *   sudo apt-get install clamav clamav-daemon
 *   sudo systemctl start clamav-daemon
 * 
 * Installation (macOS):
 *   brew install clamav
 *   sudo clamdscan --version (test installation)
 */

let clamav = null;
try {
  clamav = require('clamav.js');
} catch {
  clamav = null;
}

let scanner = null;
let scannerAvailable = false;

/**
 * Initialize ClamAV scanner
 * Attempts to connect to local clamd daemon
 * Falls back gracefully if unavailable
 */
function initScanner() {
  if (!clamav) {
    console.warn('⚠️  clamav.js module not installed - virus scanning disabled');
    scannerAvailable = false;
    return;
  }
  try {
    scanner = clamav.createScanner(
      Number(process.env.CLAMAV_PORT || 3310),
      process.env.CLAMAV_HOST || 'localhost'
    );
    scannerAvailable = true;
    console.log('✅ ClamAV scanner initialized');
  } catch (error) {
    console.warn('⚠️  ClamAV scanner not available:', error.message);
    console.warn('⚠️  File uploads will proceed WITHOUT virus scanning!');
    console.warn('⚠️  Install ClamAV: sudo apt-get install clamav clamav-daemon');
    scannerAvailable = false;
  }
}

// Initialize on module load
initScanner();

/**
 * Scan a file buffer for viruses
 * 
 * @param {Buffer} fileBuffer - File content as Buffer
 * @param {string} filename - Original filename (for logging)
 * @returns {Promise<{isClean: boolean, virusName: string|null, skipped: boolean}>}
 */
async function scanBuffer(fileBuffer, filename = 'unknown') {
  // If ClamAV is not available, skip scanning (with warning log)
  if (!scannerAvailable || !scanner) {
    console.warn(`⚠️  Virus scan SKIPPED for ${filename} - ClamAV not available`);
    return {
      isClean: true, // Allow upload (but log warning)
      virusName: null,
      skipped: true,
    };
  }

  try {
    console.log(`🔍 Scanning file: ${filename} (${fileBuffer.length} bytes)`);

    // Scan the buffer
    const result = await scanner.scanBuffer(fileBuffer);

    if (result.isInfected) {
      console.error(`🚨 VIRUS DETECTED in ${filename}: ${result.viruses.join(', ')}`);
      return {
        isClean: false,
        virusName: result.viruses.join(', '),
        skipped: false,
      };
    }

    console.log(`✅ File clean: ${filename}`);
    return {
      isClean: true,
      virusName: null,
      skipped: false,
    };
  } catch (error) {
    console.error(`❌ Virus scan error for ${filename}:`, error.message);

    // On scan error, be cautious: reject the file
    // (Alternative: allow upload with warning, but this is less secure)
    return {
      isClean: false,
      virusName: `Scan error: ${error.message}`,
      skipped: false,
    };
  }
}

/**
 * Check if virus scanning is available
 * @returns {boolean}
 */
function isScannerAvailable() {
  return scannerAvailable;
}

module.exports = {
  scanBuffer,
  isScannerAvailable,
};
