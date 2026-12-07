import 'dart:io';
import 'package:image/image.dart' as img;

/// Extracts the ghost from assets/images/ghostech_logo.png
/// by cropping to non-black pixels and making black background transparent.
void main() async {
  print('🎃 Ghost Logo Extractor v1.0');
  print('─' * 50);

  final inputPath = 'assets/images/ghostech_logo.png';
  final outputPath = 'assets/images/logo_transparent.png';

  // Read the input image
  final inputFile = File(inputPath);
  if (!inputFile.existsSync()) {
    print('❌ Error: $inputPath not found');
    exit(1);
  }

  print('📖 Reading $inputPath...');
  final bytes = await inputFile.readAsBytes();
  final image = img.decodeImage(bytes);

  if (image == null) {
    print('❌ Error: Failed to decode image');
    exit(1);
  }

  print('✓ Image loaded: ${image.width}x${image.height} pixels');

  // Find bounding box of non-black pixels (threshold: r>30 or g>30 or b>30)
  int minX = image.width;
  int minY = image.height;
  int maxX = 0;
  int maxY = 0;

  print('🔍 Detecting ghost region...');
  
  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      final r = pixel.r.round();
      final g = pixel.g.round();
      final b = pixel.b.round();

      if (r > 30 || g > 30 || b > 30) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }

  if (minX >= maxX || minY >= maxY) {
    print('❌ Error: Could not find ghost region (all pixels are black?)');
    exit(1);
  }

  print('✓ Ghost found at: ($minX, $minY) to ($maxX, $maxY)');

  // Add padding (10% of the ghost size on each side)
  final ghostWidth = maxX - minX + 1;
  final ghostHeight = maxY - minY + 1;
  final paddingX = (ghostWidth * 0.1).round();
  final paddingY = (ghostHeight * 0.1).round();

  minX = (minX - paddingX).clamp(0, image.width - 1);
  minY = (minY - paddingY).clamp(0, image.height - 1);
  maxX = (maxX + paddingX).clamp(0, image.width - 1);
  maxY = (maxY + paddingY).clamp(0, image.height - 1);

  final cropWidth = maxX - minX + 1;
  final cropHeight = maxY - minY + 1;

  print('✓ Crop region with padding: ($minX, $minY) ${cropWidth}x$cropHeight');

  // Crop to the ghost region
  final cropped = img.copyCrop(
    image,
    x: minX,
    y: minY,
    width: cropWidth,
    height: cropHeight,
  );

  print('🎨 Making black background transparent...');

  // Make black pixels transparent (keep pixels where r>30 or g>30 or b>30)
  for (int y = 0; y < cropped.height; y++) {
    for (int x = 0; x < cropped.width; x++) {
      final pixel = cropped.getPixel(x, y);
      final r = pixel.r.round();
      final g = pixel.g.round();
      final b = pixel.b.round();

      if (r <= 30 && g <= 30 && b <= 30) {
        // Black pixel -> make fully transparent
        cropped.setPixel(x, y, img.ColorRgba8(0, 0, 0, 0));
      }
    }
  }

  print('✓ Transparency applied');

  // Ensure square aspect ratio by padding with transparent pixels
  final targetSize = cropWidth > cropHeight ? cropWidth : cropHeight;
  final offsetX = ((targetSize - cropWidth) / 2).round();
  final offsetY = ((targetSize - cropHeight) / 2).round();

  print('📐 Creating square canvas: ${targetSize}x$targetSize...');
  
  final squared = img.Image(width: targetSize, height: targetSize, numChannels: 4);
  // Fill with transparent
  img.fill(squared, color: img.ColorRgba8(0, 0, 0, 0));
  
  // Composite the cropped ghost onto the center
  img.compositeImage(squared, cropped, dstX: offsetX, dstY: offsetY);

  // Save as PNG
  print('💾 Saving to $outputPath...');
  final outputFile = File(outputPath);
  await outputFile.writeAsBytes(img.encodePng(squared));

  print('✓ Success! Ghost logo extracted to $outputPath');
  print('   Size: ${squared.width}x${squared.height} pixels');
  print('');
  print('🎉 Next: Run "flutter pub run flutter_launcher_icons" to generate icons');
}
