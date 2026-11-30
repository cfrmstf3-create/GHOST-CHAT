import 'dart:io';
import 'dart:math';
import 'package:image/image.dart' as img;

Future<void> main() async {
  final outDir = Directory('assets/images/backgrounds');
  await outDir.create(recursive: true);

  await generateGradients();
  await generateAbstractPatterns();
  await generateSpaceBackgrounds();
  await generateNatureBackgrounds();
  print('Done. Backgrounds written to assets/images/backgrounds/');
}

img.Image makeCanvas() => img.Image(width: 1080, height: 1920);

// Helper to safely extract int from map
int _i(Map<String, dynamic> m, String key) => (m[key] as num).toInt();

Future<void> generateGradients() async {
  final List<Map<String, dynamic>> gradients = [
    {
      'name': 'gradient_1',
      'r1': 0x66,
      'g1': 0x7E,
      'b1': 0xEA,
      'r2': 0x76,
      'g2': 0x4B,
      'b2': 0xA2
    },
    {
      'name': 'gradient_2',
      'r1': 0xFF,
      'g1': 0x41,
      'b1': 0x6C,
      'r2': 0xFF,
      'g2': 0x4B,
      'b2': 0x2B
    },
    {
      'name': 'gradient_3',
      'r1': 0x11,
      'g1': 0x99,
      'b1': 0x8E,
      'r2': 0x38,
      'g2': 0xEF,
      'b2': 0x7D
    },
    {
      'name': 'gradient_4',
      'r1': 0xFC,
      'g1': 0x46,
      'b1': 0x6B,
      'r2': 0xFF,
      'g2': 0xD9,
      'b2': 0x3D
    },
    {
      'name': 'gradient_5',
      'r1': 0x6A,
      'g1': 0x11,
      'b1': 0xCB,
      'r2': 0x25,
      'g2': 0x75,
      'b2': 0xFC
    },
    {
      'name': 'gradient_6',
      'r1': 0xFF,
      'g1': 0x51,
      'b1': 0x2F,
      'r2': 0xDD,
      'g2': 0x24,
      'b2': 0x76
    },
    {
      'name': 'gradient_7',
      'r1': 0x00,
      'g1': 0xC9,
      'b1': 0xFF,
      'r2': 0x92,
      'g2': 0xFE,
      'b2': 0x9D
    },
    {
      'name': 'gradient_8',
      'r1': 0xFF,
      'g1': 0xB7,
      'b1': 0x5E,
      'r2': 0xED,
      'g2': 0x8F,
      'b2': 0x03
    },
    {
      'name': 'gradient_9',
      'r1': 0x1E,
      'g1': 0x3C,
      'b1': 0x72,
      'r2': 0x2A,
      'g2': 0x52,
      'b2': 0x98
    },
    {
      'name': 'gradient_10',
      'r1': 0xFF,
      'g1': 0x51,
      'b1': 0x2F,
      'r2': 0xF0,
      'g2': 0x98,
      'b2': 0x19
    },
  ];

  for (final g in gradients) {
    final image = makeCanvas();
    final r1 = _i(g, 'r1');
    final r2 = _i(g, 'r2');
    final g1 = _i(g, 'g1');
    final g2 = _i(g, 'g2');
    final b1 = _i(g, 'b1');
    final b2 = _i(g, 'b2');
    for (int y = 0; y < image.height; y++) {
      final t = y / image.height;
      final r = (r1 * (1 - t) + r2 * t).round().clamp(0, 255);
      final gv = (g1 * (1 - t) + g2 * t).round().clamp(0, 255);
      final b = (b1 * (1 - t) + b2 * t).round().clamp(0, 255);
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, r, gv, b, 255);
      }
    }
    final name = g['name'] as String;
    final file = File('assets/images/backgrounds/$name.png');
    await file.writeAsBytes(img.encodePng(image));
    print('OK $name.png');
  }
}

Future<void> generateAbstractPatterns() async {
  final rng = Random(42);
  final palettes = [
    [0x667eea, 0x764ba2, 0x6a11cb],
    [0xff416c, 0xff4b2b, 0xf09819],
    [0x11998e, 0x38ef7d, 0x00c9ff],
    [0xfc466b, 0xffd93d, 0xff512f],
    [0x6a11cb, 0x2575fc, 0x00c9ff],
  ];
  for (int i = 0; i < 5; i++) {
    final image = makeCanvas();
    // Dark base
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, 15, 15, 25, 255);
      }
    }
    final pal = palettes[i];
    // Draw blended circles
    for (int j = 0; j < 60; j++) {
      final cx = rng.nextInt(image.width);
      final cy = rng.nextInt(image.height);
      final radius = rng.nextInt(180) + 60;
      final c = pal[rng.nextInt(pal.length)];
      final r = (c >> 16) & 0xFF;
      final gv = (c >> 8) & 0xFF;
      final b = c & 0xFF;
      img.fillCircle(image,
          x: cx,
          y: cy,
          radius: radius,
          color: img.ColorRgba8(r, gv, b, 60 + rng.nextInt(80)));
    }
    final file = File('assets/images/backgrounds/abstract_${i + 1}.png');
    await file.writeAsBytes(img.encodePng(image));
    print('OK abstract_${i + 1}.png');
  }
}

Future<void> generateSpaceBackgrounds() async {
  final rng = Random(99);
  final List<Map<String, dynamic>> themes = [
    {
      'name': 'galaxy_1',
      'r': 10,
      'g': 20,
      'b': 80,
      'sr': 100,
      'sg': 150,
      'sb': 255
    },
    {
      'name': 'galaxy_2',
      'r': 40,
      'g': 10,
      'b': 70,
      'sr': 180,
      'sg': 80,
      'sb': 255
    },
    {
      'name': 'galaxy_3',
      'r': 80,
      'g': 10,
      'b': 10,
      'sr': 255,
      'sg': 80,
      'sb': 50
    },
    {
      'name': 'galaxy_4',
      'r': 5,
      'g': 40,
      'b': 30,
      'sr': 80,
      'sg': 255,
      'sb': 150
    },
    {
      'name': 'galaxy_5',
      'r': 80,
      'g': 40,
      'b': 5,
      'sr': 255,
      'sg': 160,
      'sb': 40
    },
    {
      'name': 'galaxy_6',
      'r': 70,
      'g': 10,
      'b': 50,
      'sr': 255,
      'sg': 120,
      'sb': 200
    },
    {
      'name': 'galaxy_7',
      'r': 5,
      'g': 60,
      'b': 80,
      'sr': 50,
      'sg': 220,
      'sb': 255
    },
    {
      'name': 'galaxy_8',
      'r': 5,
      'g': 5,
      'b': 5,
      'sr': 180,
      'sg': 180,
      'sb': 180
    },
    {
      'name': 'galaxy_9',
      'r': 10,
      'g': 10,
      'b': 40,
      'sr': 220,
      'sg': 220,
      'sb': 255
    },
    {
      'name': 'galaxy_10',
      'r': 30,
      'g': 20,
      'b': 10,
      'sr': 200,
      'sg': 160,
      'sb': 100
    },
  ];

  for (final t in themes) {
    final image = makeCanvas();
    final tr = _i(t, 'r');
    final tg = _i(t, 'g');
    final tb = _i(t, 'b');
    final sr = _i(t, 'sr');
    final sg = _i(t, 'sg');
    final sb = _i(t, 'sb');
    // Base color gradient
    for (int y = 0; y < image.height; y++) {
      final frac = y / image.height;
      final r = (tr + tr * 0.5 * frac).round().clamp(0, 255);
      final gv = (tg + tg * 0.5 * frac).round().clamp(0, 255);
      final b = (tb + tb * 0.5 * frac).round().clamp(0, 255);
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, r, gv, b, 255);
      }
    }
    // Stars
    for (int s = 0; s < 800; s++) {
      final x = rng.nextInt(image.width);
      final y = rng.nextInt(image.height);
      final brightness = 150 + rng.nextInt(106);
      final size = rng.nextInt(3);
      img.fillCircle(image,
          x: x,
          y: y,
          radius: size + 1,
          color: img.ColorRgba8(
              brightness, brightness, brightness + 20, brightness));
    }
    // Nebula blobs
    for (int n = 0; n < 8; n++) {
      final x = rng.nextInt(image.width);
      final y = rng.nextInt(image.height);
      img.fillCircle(image,
          x: x,
          y: y,
          radius: 80 + rng.nextInt(200),
          color: img.ColorRgba8(sr, sg, sb, 30 + rng.nextInt(40)));
    }
    final name = t['name'] as String;
    final file = File('assets/images/backgrounds/$name.png');
    await file.writeAsBytes(img.encodePng(image));
    print('OK $name.png');
  }
}

Future<void> generateNatureBackgrounds() async {
  final rng = Random(77);
  final List<Map<String, dynamic>> nature = [
    {
      'name': 'nature_1',
      'sky1r': 255,
      'sky1g': 120,
      'sky1b': 50,
      'sky2r': 255,
      'sky2g': 200,
      'sky2b': 100,
      'groundr': 60,
      'groundg': 80,
      'groundb': 40
    },
    {
      'name': 'nature_2',
      'sky1r': 30,
      'sky1g': 80,
      'sky1b': 180,
      'sky2r': 80,
      'sky2g': 160,
      'sky2b': 220,
      'groundr': 20,
      'groundg': 60,
      'groundb': 120
    },
    {
      'name': 'nature_3',
      'sky1r': 60,
      'sky1g': 120,
      'sky1b': 40,
      'sky2r': 100,
      'sky2g': 180,
      'sky2b': 80,
      'groundr': 30,
      'groundg': 80,
      'groundb': 20
    },
    {
      'name': 'nature_4',
      'sky1r': 220,
      'sky1g': 160,
      'sky1b': 80,
      'sky2r': 255,
      'sky2g': 220,
      'sky2b': 150,
      'groundr': 180,
      'groundg': 140,
      'groundb': 80
    },
    {
      'name': 'nature_5',
      'sky1r': 20,
      'sky1g': 200,
      'sky1b': 220,
      'sky2r': 100,
      'sky2g': 80,
      'sky2b': 200,
      'groundr': 5,
      'groundg': 20,
      'groundb': 60
    },
  ];

  for (final n in nature) {
    final image = makeCanvas();
    final horizon = (image.height * 0.6).round();
    final sky1r = _i(n, 'sky1r');
    final sky1g = _i(n, 'sky1g');
    final sky1b = _i(n, 'sky1b');
    final sky2r = _i(n, 'sky2r');
    final sky2g = _i(n, 'sky2g');
    final sky2b = _i(n, 'sky2b');
    final groundr = _i(n, 'groundr');
    final groundg = _i(n, 'groundg');
    final groundb = _i(n, 'groundb');
    // Sky
    for (int y = 0; y < horizon; y++) {
      final t = y / horizon;
      final r = (sky1r * (1 - t) + sky2r * t).round().clamp(0, 255);
      final gv = (sky1g * (1 - t) + sky2g * t).round().clamp(0, 255);
      final b = (sky1b * (1 - t) + sky2b * t).round().clamp(0, 255);
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, r, gv, b, 255);
      }
    }
    // Ground
    for (int y = horizon; y < image.height; y++) {
      final t = (y - horizon) / (image.height - horizon);
      final r = (groundr * (1 - t * 0.4)).round().clamp(0, 255);
      final gv = (groundg * (1 - t * 0.4)).round().clamp(0, 255);
      final b = (groundb * (1 - t * 0.4)).round().clamp(0, 255);
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, r, gv, b, 255);
      }
    }
    // Simple sun/moon circle
    final sunX = 200 + rng.nextInt(680);
    final sunY = 100 + rng.nextInt(200);
    img.fillCircle(image,
        x: sunX,
        y: sunY,
        radius: 80,
        color: img.ColorRgba8(255, 240, 180, 200));
    final name = n['name'] as String;
    final file = File('assets/images/backgrounds/$name.png');
    await file.writeAsBytes(img.encodePng(image));
    print('OK $name.png');
  }
}
