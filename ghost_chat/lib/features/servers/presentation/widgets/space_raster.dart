// Flutter 3.50 marks material.dart deprecated; the rest of the app still uses it.
// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;

/// Low-poly room drawn by Flutter itself. Filament's shader on this machine
/// paints ordinary surfaces black, so the room no longer goes through it.
class SpaceMesh {
  final Float32List soup;
  final Float32List color;
  final Float32List normals;
  final double minY;

  const SpaceMesh(this.soup, this.color, this.normals, this.minY);

  int get triangles => color.length ~/ 3;

  static final Map<String, Future<SpaceMesh>> _cache = {};

  static Future<SpaceMesh> load(String file) {
    return _cache[file] ??= _parse('assets/world/$file.glb');
  }
}

class SpaceObject {
  final SpaceMesh mesh;
  final double x;
  final double y;
  final double z;
  final double yaw;
  final double pitch;
  final double scale;
  final bool plantFeet;
  final int layer;

  const SpaceObject({
    required this.mesh,
    required this.x,
    required this.y,
    required this.z,
    this.yaw = 0,
    this.pitch = 0,
    this.scale = 1,
    this.plantFeet = false,
    this.layer = 1,
  });
}

class SpaceCharacterTag {
  final String name;
  final double x;
  final double y;
  final double z;
  final bool speaking;
  final String? emote;

  const SpaceCharacterTag({
    required this.name,
    required this.x,
    required this.y,
    required this.z,
    this.speaking = false,
    this.emote,
  });
}

class SpacePainter extends CustomPainter {
  final List<SpaceObject> objects;
  final Vector3 eye;
  final Vector3 focus;
  final Color sky;
  final Color skyTop;
  final Color horizon;
  final double fov;
  final List<(double, double)> shadows;
  final (double, double, double)? hearth;
  final double time;
  final String mood; // 'sunset', 'day', 'night'
  final bool hasWater;
  final List<SpaceCharacterTag> characterTags;

  const SpacePainter({
    required this.objects,
    required this.eye,
    required this.focus,
    required this.sky,
    required this.skyTop,
    required this.horizon,
    this.fov = 50,
    this.shadows = const [],
    this.hearth,
    this.time = 0,
    this.mood = 'sunset',
    this.hasWater = false,
    this.characterTags = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final isNight = mood == 'night';
    final isDay = mood == 'day';

    // 1. Zengin 4-duraklı atmosferik gökyüzü
    final topColor = isNight
        ? const Color(0xFF090E1C)
        : (isDay ? const Color(0xFF2B6CB0) : skyTop);
    final midColor = isNight
        ? const Color(0xFF141F3A)
        : (isDay ? const Color(0xFF63B3ED) : sky);
    final horColor = isNight
        ? const Color(0xFF273654)
        : (isDay ? const Color(0xFFD6F1FF) : horizon);

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, midColor, horColor],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Offset.zero & size),
    );

    // 2. Gece parıldayan yıldızlar
    if (isNight || hearth != null) {
      final starPaint = Paint();
      for (var i = 0; i < 42; i++) {
        final sx = ((i * 197.3) % 100) / 100 * size.width;
        final sy = ((i * 73.1) % 44) / 100 * size.height;
        final twinkle =
            0.35 + 0.65 * (0.5 + 0.5 * math.sin(time * 2.1 + i * 1.7));
        final radius = (i % 5 == 0) ? 1.8 : 1.1;
        starPaint.color =
            Colors.white.withValues(alpha: (isNight ? 0.85 : 0.35) * twinkle);
        canvas.drawCircle(Offset(sx, sy), radius, starPaint);
      }
    }

    // 3. Hacimsel Güneş / Ay diski + 3 katmanlı hale (How the Fish atmosferi)
    final orbPos = Offset(
      size.width * (isDay ? 0.76 : 0.72),
      size.height * (isNight ? 0.17 : 0.22),
    );
    final orbBase = isNight
        ? const Color(0xFFDCEBFF)
        : (isDay ? const Color(0xFFFFF7D6) : const Color(0xFFFFC98B));
    final haloColor = isNight
        ? const Color(0x448AB4F8)
        : (isDay ? const Color(0x55FFE699) : const Color(0x66FF9B54));

    canvas.drawCircle(
      orbPos,
      size.shortestSide * 0.22,
      Paint()
        ..color = haloColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42),
    );
    canvas.drawCircle(
      orbPos,
      size.shortestSide * 0.095,
      Paint()
        ..color = orbBase.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawCircle(
      orbPos,
      size.shortestSide * (isNight ? 0.042 : 0.052),
      Paint()..color = orbBase.withValues(alpha: 0.95),
    );

    // 4. Yavaşça süzülen stilize bulutlar
    final cloudPaint = Paint()
      ..color = (isNight
              ? const Color(0xFF94A3B8)
              : (isDay ? Colors.white : const Color(0xFFFFDFC4)))
          .withValues(alpha: isNight ? 0.12 : 0.24)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    for (var i = 0; i < 4; i++) {
      final speed = 6.0 + i * 2.5;
      final cx = ((i * 290 + time * speed) % (size.width + 260)) - 130;
      final cy = size.height * (0.14 + (i % 3) * 0.09);
      final cw = 90.0 + (i % 2) * 55.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: cw, height: 22),
          const Radius.circular(14),
        ),
        cloudPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx + 16, cy - 10), width: cw * 0.65, height: 18),
          const Radius.circular(12),
        ),
        cloudPaint,
      );
    }

    // 5. Uzak ufuk silueti (yumuşak adalar / dağlar)
    final horizonY = size.height * 0.49;
    final hillPath = Path()..moveTo(0, horizonY + 40);
    for (var x = 0.0; x <= size.width + 40; x += 40) {
      final ridge = math.sin(x * 0.008 + 0.6) * 20 + math.cos(x * 0.019) * 10;
      hillPath.lineTo(x, horizonY - 10 + ridge);
    }
    hillPath
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      hillPath,
      Paint()
        ..color = Color.lerp(horColor, topColor, 0.42)!.withValues(alpha: 0.45),
    );

    if (size.width < 2 || size.height < 2 || objects.isEmpty) return;

    final cam = _Cam(eye, focus, fov, size);
    final layers = <List<_DrawTri>>[[], [], []];
    for (final object in objects) {
      final matrix = Matrix4.compose(
        Vector3(
          object.x,
          object.y - (object.plantFeet ? object.mesh.minY * object.scale : 0),
          object.z,
        ),
        Quaternion.axisAngle(Vector3(0, 1, 0), object.yaw) *
            Quaternion.axisAngle(Vector3(1, 0, 0), object.pitch),
        Vector3(object.scale, object.scale, object.scale),
      );
      final storage = matrix.storage;
      final soup = object.mesh.soup;
      final color = object.mesh.color;
      for (var t = 0; t < object.mesh.triangles; t++) {
        final o = t * 9;
        final ax = _tx(storage, soup[o], soup[o + 1], soup[o + 2]);
        final ay = _ty(storage, soup[o], soup[o + 1], soup[o + 2]);
        final az = _tz(storage, soup[o], soup[o + 1], soup[o + 2]);
        final bx = _tx(storage, soup[o + 3], soup[o + 4], soup[o + 5]);
        final by = _ty(storage, soup[o + 3], soup[o + 4], soup[o + 5]);
        final bz = _tz(storage, soup[o + 3], soup[o + 4], soup[o + 5]);
        final cx = _tx(storage, soup[o + 6], soup[o + 7], soup[o + 8]);
        final cy = _ty(storage, soup[o + 6], soup[o + 7], soup[o + 8]);
        final cz = _tz(storage, soup[o + 6], soup[o + 7], soup[o + 8]);
        final normal = object.mesh.normals;
        final na =
            _worldNormal(storage, normal[o], normal[o + 1], normal[o + 2]);
        final nb =
            _worldNormal(storage, normal[o + 3], normal[o + 4], normal[o + 5]);
        final nc =
            _worldNormal(storage, normal[o + 6], normal[o + 7], normal[o + 8]);
        final red = color[t * 3];
        final green = color[t * 3 + 1];
        final blue = color[t * 3 + 2];
        final ground = object.layer == 0;
        final tintA =
            _tint(red, green, blue, _shadeNormal(na), ax, ay, az, ground);
        final tintB =
            _tint(red, green, blue, _shadeNormal(nb), bx, by, bz, ground);
        final tintC =
            _tint(red, green, blue, _shadeNormal(nc), cx, cy, cz, ground);
        final bucket = layers[object.layer.clamp(0, 2)];
        cam.add(
          ax,
          ay,
          az,
          bx,
          by,
          bz,
          cx,
          cy,
          cz,
          tintA,
          tintB,
          tintC,
          horColor,
          bucket,
        );
      }
    }

    // 6. 3D katmanları çiz + su parıltısı ve yumuşak temas gölgeleri
    for (var layerIndex = 0; layerIndex < layers.length; layerIndex++) {
      final batch = layers[layerIndex];
      if (batch.isNotEmpty) {
        batch.sort((a, b) => b.depth.compareTo(a.depth));
        final points = List<Offset>.generate(
          batch.length * 3,
          (i) {
            final tri = batch[i ~/ 3];
            return switch (i % 3) {
              0 => Offset(tri.ax, tri.ay),
              1 => Offset(tri.bx, tri.by),
              _ => Offset(tri.cx, tri.cy),
            };
          },
          growable: false,
        );
        final colors = List<Color>.generate(
          batch.length * 3,
          (i) => switch (i % 3) {
            0 => batch[i ~/ 3].colorA,
            1 => batch[i ~/ 3].colorB,
            _ => batch[i ~/ 3].colorC,
          },
          growable: false,
        );
        canvas.drawVertices(
          ui.Vertices(ui.VertexMode.triangles, points, colors: colors),
          BlendMode.srcOver,
          Paint()
            ..isAntiAlias = true
            ..filterQuality = FilterQuality.high,
        );
      }

      // Zemin/su katmanından hemen sonra su parıltıları + yumuşak zemin gölgeleri
      if (layerIndex == 0) {
        if (hasWater) {
          _paintWaterShimmer(canvas, size, orbPos, orbBase);
        }
        _paintContactShadows(canvas, cam);
      }
    }

    // 7. Kamp ateşi / ocak 3D hacimsel parlaması
    final fire = hearth;
    if (fire != null) {
      final fireCam = cam._cz(fire.$1, fire.$2 + 0.35, fire.$3);
      if (fireCam.z > 0.3) {
        final fPos = cam._project(fireCam);
        final flicker =
            0.88 + 0.14 * math.sin(time * 9.5) + 0.08 * math.cos(time * 15.0);
        canvas.drawCircle(
          fPos,
          56 * flicker,
          Paint()
            ..color = const Color(0x55FF8A2B)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
        );
        canvas.drawCircle(
          fPos,
          22 * flicker,
          Paint()
            ..color = const Color(0x88FFE082)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
        );
      }
    }

    // 8. Canlı ortam parçacıkları (ateş böcekleri / kıvılcımlar / deniz ışıltıları)
    _paintAmbientParticles(canvas, size, isNight);

    // 9. 3D uzayda karakter isim etiketleri + konuşma halkası + emote balonu
    _paintCharacterTags(canvas, cam);

    // 10. Sinematik yumuşak vinyet
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.92,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: isNight ? 0.28 : 0.16),
          ],
          stops: const [0.62, 1.0],
        ).createShader(Offset.zero & size),
    );
  }

  void _paintWaterShimmer(
      Canvas canvas, Size size, Offset orbPos, Color orbBase) {
    final shimmerPaint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 16; i++) {
      final t = i / 16.0;
      final y = size.height * (0.50 + t * 0.42);
      final sway = math.sin(time * 2.2 + i * 1.1) * (10 + t * 18);
      final width = (22 + t * 72) * (0.7 + 0.3 * math.sin(time * 3.1 + i));
      final cx = orbPos.dx + sway;
      shimmerPaint
        ..color = orbBase.withValues(alpha: (0.28 - t * 0.16).clamp(0.05, 0.3))
        ..strokeWidth = 1.6 + t * 1.4;
      canvas.drawLine(
        Offset(cx - width * 0.5, y),
        Offset(cx + width * 0.5, y),
        shimmerPaint,
      );
    }
  }

  void _paintContactShadows(Canvas canvas, _Cam cam) {
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    for (final spot in shadows) {
      final c = cam._cz(spot.$1, 0.04, spot.$2);
      if (c.z <= 0.4) continue;
      final p = cam._project(c);
      final r = (240 / c.z).clamp(8.0, 38.0);
      canvas.drawOval(
        Rect.fromCenter(center: p, width: r * 1.7, height: r * 0.65),
        shadowPaint,
      );
    }
  }

  void _paintAmbientParticles(Canvas canvas, Size size, bool isNight) {
    final pPaint = Paint();
    final isFire = hearth != null;
    for (var i = 0; i < 24; i++) {
      final phase = (time * (isFire ? 0.22 : 0.12) + i * 0.37) % 1.0;
      final px = ((i * 113.7 + math.sin(time + i) * 28) % size.width).abs();
      final py = isFire
          ? size.height * (0.88 - phase * 0.55)
          : size.height * (0.35 + ((i * 47.3) % 55) / 100) +
              math.sin(time * 1.5 + i) * 14;
      final alpha = math.sin(phase * math.pi).clamp(0.0, 1.0);
      final color = isFire
          ? const Color(0xFFFFB74D)
          : (isNight ? const Color(0xFF93C5FD) : const Color(0xFFFFF3C4));
      pPaint.color = color.withValues(alpha: alpha * 0.72);
      canvas.drawCircle(Offset(px, py), isFire ? 2.1 : 1.7, pPaint);
    }
  }

  void _paintCharacterTags(Canvas canvas, _Cam cam) {
    for (final tag in characterTags) {
      final c = cam._cz(tag.x, tag.y, tag.z);
      if (c.z <= 0.4) continue;
      final p = cam._project(c);
      final label = tag.emote != null && tag.emote!.isNotEmpty
          ? '${tag.name} · ${tag.emote}'
          : tag.name;

      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: tag.speaking ? const Color(0xFF86EFAC) : Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 180);

      final pillW = tp.width + (tag.speaking ? 26 : 16);
      const pillH = 22.0;
      final rect = Rect.fromCenter(
        center: Offset(p.dx, p.dy - 14),
        width: pillW,
        height: pillH,
      );

      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(11)),
        Paint()..color = const Color(0xB80E1018),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(11)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tag.speaking ? 1.4 : 0.8
          ..color = tag.speaking
              ? const Color(0xFF4ADE80)
              : Colors.white.withValues(alpha: 0.2),
      );

      if (tag.speaking) {
        final pulse = 3.2 + 1.4 * math.sin(time * 8.0);
        canvas.drawCircle(
          Offset(rect.left + 10, rect.center.dy),
          pulse,
          Paint()..color = const Color(0xFF4ADE80),
        );
      }

      tp.paint(
        canvas,
        Offset(
          rect.left + (tag.speaking ? 18 : 8),
          rect.center.dy - tp.height / 2,
        ),
      );
    }
  }

  (double, double, double) _tint(
    double r,
    double g,
    double b,
    double shade,
    double x,
    double y,
    double z,
    bool ground,
  ) {
    // How-the-Fish / Firewatch tarzı sıcak güneş + soğuk gölge yarımküre ışıklandırması
    final isNight = mood == 'night';
    final lit = ((shade - 0.35) / 0.65).clamp(0.0, 1.0);
    final keyR = isNight ? 0.66 : 1.08;
    final keyG = isNight ? 0.78 : 1.00;
    final keyB = isNight ? 1.06 : 0.88;
    final ambR = isNight ? 0.24 : 0.42;
    final ambG = isNight ? 0.30 : 0.46;
    final ambB = isNight ? 0.48 : 0.64;

    r *= ambR + (keyR - ambR) * lit;
    g *= ambG + (keyG - ambG) * lit;
    b *= ambB + (keyB - ambB) * lit;

    if (ground) {
      final n = _noise(x, z);
      r *= 0.82 + n * 0.30;
      g *= 0.78 + n * 0.36;
      b *= 0.74 + n * 0.24;
      final fire = hearth;
      if (fire != null) {
        final flicker = 0.90 + 0.12 * math.sin(time * 8.0);
        final dx = x - fire.$1;
        final dz = z - fire.$3;
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist < 4.2) {
          final k = (1 - dist / 4.2) * flicker;
          r = r * (1 - k * 0.7) + 0.58 * k;
          g = g * (1 - k * 0.7) + 0.30 * k;
          b = b * (1 - k * 0.7) + 0.10 * k;
        }
      }
      for (final spot in shadows) {
        final dx = x - spot.$1;
        final dz = z - spot.$2;
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist < 1.35) {
          final k = 1 - dist / 1.35;
          final dim = 1 - 0.38 * k;
          r *= dim;
          g *= dim;
          b *= dim;
        }
      }
    }
    final fire = hearth;
    if (!ground && fire != null) {
      final flicker = 0.90 + 0.12 * math.sin(time * 8.0);
      final dx = x - fire.$1;
      final dy = y - fire.$2;
      final dz = z - fire.$3;
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist < 6.8) {
        final k = (1 - dist / 6.8) * flicker;
        r += 0.54 * k;
        g += 0.22 * k;
        b += 0.05 * k;
      }
    }
    return (r, g, b);
  }

  @override
  bool shouldRepaint(SpacePainter oldDelegate) => true;
}

class _DrawTri {
  final double ax, ay, bx, by, cx, cy, depth;
  final Color colorA, colorB, colorC;
  const _DrawTri(this.ax, this.ay, this.bx, this.by, this.cx, this.cy,
      this.depth, this.colorA, this.colorB, this.colorC);
}

class _Cam {
  final double ex, ey, ez;
  final double tanHalf;
  final double aspect;
  final Size size;
  late final double rx, ry, rz;
  late final double ux, uy, uz;
  late final double fx, fy, fz;

  _Cam(Vector3 eye, Vector3 focus, double fov, Size canvas)
      : ex = eye.x,
        ey = eye.y,
        ez = eye.z,
        tanHalf = math.tan(fov * math.pi / 360),
        aspect = canvas.width / math.max(1.0, canvas.height),
        size = canvas {
    var fxx = focus.x - eye.x;
    var fyy = focus.y - eye.y;
    var fzz = focus.z - eye.z;
    final fl = math.sqrt(fxx * fxx + fyy * fyy + fzz * fzz);
    fxx /= fl;
    fyy /= fl;
    fzz /= fl;
    var rxx = -fzz;
    var rzz = fxx;
    final rl = math.sqrt(rxx * rxx + rzz * rzz);
    rxx /= rl;
    rzz /= rl;
    fx = fxx;
    fy = fyy;
    fz = fzz;
    rx = rxx;
    ry = 0;
    rz = rzz;
    ux = ry * fz - rz * fy;
    uy = rz * fx - rx * fz;
    uz = rx * fy - ry * fx;
  }

  void add(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
    double cx,
    double cy,
    double cz,
    (double, double, double) linearA,
    (double, double, double) linearB,
    (double, double, double) linearC,
    Color horizon,
    List<_DrawTri> out,
  ) {
    final poly = _clipNear([
      _CamVertex(_cz(ax, ay, az), _srgb(linearA.$1, linearA.$2, linearA.$3)),
      _CamVertex(_cz(bx, by, bz), _srgb(linearB.$1, linearB.$2, linearB.$3)),
      _CamVertex(_cz(cx, cy, cz), _srgb(linearC.$1, linearC.$2, linearC.$3)),
    ]);
    if (poly.length < 3) return;

    Color fogged(_CamVertex vertex) {
      final fog = ((vertex.point.z - 8) / 22).clamp(0.0, 0.72).toDouble();
      return Color.lerp(vertex.color, horizon, fog)!;
    }

    final p0 = _project(poly[0].point);
    for (var i = 1; i < poly.length - 1; i++) {
      final p1 = _project(poly[i].point);
      final p2 = _project(poly[i + 1].point);
      final depth =
          (poly[0].point.z + poly[i].point.z + poly[i + 1].point.z) / 3;
      out.add(_DrawTri(
        p0.dx,
        p0.dy,
        p1.dx,
        p1.dy,
        p2.dx,
        p2.dy,
        depth,
        fogged(poly[0]),
        fogged(poly[i]),
        fogged(poly[i + 1]),
      ));
    }
  }

  Vector3 _cz(double x, double y, double z) {
    final vx = x - ex, vy = y - ey, vz = z - ez;
    return Vector3(
      vx * rx + vy * ry + vz * rz,
      vx * ux + vy * uy + vz * uz,
      vx * fx + vy * fy + vz * fz,
    );
  }

  Offset _project(Vector3 p) {
    final ndcX = (p.x / p.z) / (tanHalf * aspect);
    final ndcY = (p.y / p.z) / tanHalf;
    return Offset(
      (ndcX + 1) * 0.5 * size.width,
      (1 - ndcY) * 0.5 * size.height,
    );
  }
}

class _CamVertex {
  final Vector3 point;
  final Color color;

  const _CamVertex(this.point, this.color);
}

List<_CamVertex> _clipNear(List<_CamVertex> polygon) {
  const near = 0.25;
  final out = <_CamVertex>[];
  for (var i = 0; i < polygon.length; i++) {
    final a = polygon[i];
    final b = polygon[(i + 1) % polygon.length];
    final aIn = a.point.z >= near;
    final bIn = b.point.z >= near;
    if (aIn && bIn) {
      out.add(b);
    } else if (aIn && !bIn) {
      out.add(_hit(a, b, near));
    } else if (!aIn && bIn) {
      out.add(_hit(a, b, near));
      out.add(b);
    }
  }
  return out;
}

_CamVertex _hit(_CamVertex a, _CamVertex b, double near) {
  final t = (near - a.point.z) / (b.point.z - a.point.z);
  return _CamVertex(
    a.point + (b.point - a.point) * t,
    Color.lerp(a.color, b.color, t)!,
  );
}

double _tx(Float64List m, double x, double y, double z) =>
    m[0] * x + m[4] * y + m[8] * z + m[12];
double _ty(Float64List m, double x, double y, double z) =>
    m[1] * x + m[5] * y + m[9] * z + m[13];
double _tz(Float64List m, double x, double y, double z) =>
    m[2] * x + m[6] * y + m[10] * z + m[14];

const _lightX = 0.22;
const _lightY = 0.92;
const _lightZ = 0.18;

(double, double, double) _worldNormal(
    Float64List matrix, double x, double y, double z) {
  final nx = matrix[0] * x + matrix[4] * y + matrix[8] * z;
  final ny = matrix[1] * x + matrix[5] * y + matrix[9] * z;
  final nz = matrix[2] * x + matrix[6] * y + matrix[10] * z;
  final length = math.sqrt(nx * nx + ny * ny + nz * nz);
  if (length < 1e-8) return (0, 1, 0);
  return (nx / length, ny / length, nz / length);
}

double _shadeNormal((double, double, double) normal) {
  final nd =
      (normal.$1 * _lightX + normal.$2 * _lightY + normal.$3 * _lightZ).abs();
  return 0.36 + 0.64 * nd;
}

double _noise(double x, double z) {
  final n = math.sin(x * 12.9898 + z * 78.233) * 43758.5453;
  return n - n.floor();
}

Color _srgb(double r, double g, double b) {
  int ch(double linear) {
    final c = linear.clamp(0.0, 1.0);
    final s = c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
    return (s * 255).round().clamp(0, 255);
  }

  return Color.fromARGB(255, ch(r), ch(g), ch(b));
}

Future<SpaceMesh> _parse(String asset) async {
  final data = (await rootBundle.load(asset)).buffer.asUint8List();
  var offset = 12;
  Map<String, dynamic>? json;
  Uint8List? bin;
  while (offset + 8 <= data.length) {
    final length = ByteData.sublistView(data, offset, offset + 4)
        .getUint32(0, Endian.little);
    final type = ByteData.sublistView(data, offset + 4, offset + 8)
        .getUint32(0, Endian.little);
    offset += 8;
    final chunk = data.sublist(offset, offset + length);
    offset += length;
    if (type == 0x4E4F534A) {
      json = jsonDecode(utf8.decode(chunk)) as Map<String, dynamic>;
    } else if (type == 0x004E4942) {
      bin = chunk;
    }
  }
  if (json == null || bin == null) {
    throw StateError('glb okunamadı: $asset');
  }
  final views = (json['bufferViews'] as List).cast<Map<String, dynamic>>();
  final accessors = (json['accessors'] as List).cast<Map<String, dynamic>>();
  final materials =
      (json['materials'] as List?)?.cast<Map<String, dynamic>>() ??
          const <Map<String, dynamic>>[];
  final soup = <double>[];
  final colors = <double>[];
  final normalsOut = <double>[];
  var minY = double.infinity;

  Float32List xyzOf(int accessor) {
    final acc = accessors[accessor];
    final view = views[acc['bufferView'] as int];
    final start =
        (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final count = acc['count'] as int;
    final stride = view['byteStride'] as int? ?? 12;
    final out = Float32List(count * 3);
    final bytes = ByteData.sublistView(bin!);
    for (var i = 0; i < count; i++) {
      final at = start + i * stride;
      out[i * 3] = bytes.getFloat32(at, Endian.little);
      out[i * 3 + 1] = bytes.getFloat32(at + 4, Endian.little);
      out[i * 3 + 2] = bytes.getFloat32(at + 8, Endian.little);
      if (out[i * 3 + 1] < minY) minY = out[i * 3 + 1];
    }
    return out;
  }

  Float32List vector3Of(int accessor) {
    final acc = accessors[accessor];
    final view = views[acc['bufferView'] as int];
    final start =
        (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final count = acc['count'] as int;
    final stride = view['byteStride'] as int? ?? 12;
    final bytes = ByteData.sublistView(bin!);
    final out = Float32List(count * 3);
    for (var i = 0; i < count; i++) {
      final at = start + i * stride;
      out[i * 3] = bytes.getFloat32(at, Endian.little);
      out[i * 3 + 1] = bytes.getFloat32(at + 4, Endian.little);
      out[i * 3 + 2] = bytes.getFloat32(at + 8, Endian.little);
    }
    return out;
  }

  List<int> idxOf(int accessor) {
    final acc = accessors[accessor];
    final view = views[acc['bufferView'] as int];
    final start =
        (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final count = acc['count'] as int;
    final kind = acc['componentType'] as int;
    final bytes = ByteData.sublistView(bin!);
    final out = List<int>.filled(count, 0);
    for (var i = 0; i < count; i++) {
      if (kind == 5123) {
        out[i] = bytes.getUint16(start + i * 2, Endian.little);
      } else if (kind == 5125) {
        out[i] = bytes.getUint32(start + i * 4, Endian.little);
      } else {
        out[i] = bytes.getUint8(start + i);
      }
    }
    return out;
  }

  for (final mesh in (json['meshes'] as List).cast<Map<String, dynamic>>()) {
    for (final prim
        in (mesh['primitives'] as List).cast<Map<String, dynamic>>()) {
      final attrs = prim['attributes'] as Map<String, dynamic>;
      final xyz = xyzOf(attrs['POSITION'] as int);
      final normalAccessor = attrs['NORMAL'];
      final vertexNormals =
          normalAccessor is int ? vector3Of(normalAccessor) : null;
      final idx = idxOf(prim['indices'] as int);
      final matIndex = prim['material'] as int? ?? 0;
      final factor = _factor(materials, matIndex);
      for (var t = 0; t < idx.length; t += 3) {
        _split(
          soup,
          normalsOut,
          colors,
          _meshVertex(xyz, vertexNormals, idx[t]),
          _meshVertex(xyz, vertexNormals, idx[t + 1]),
          _meshVertex(xyz, vertexNormals, idx[t + 2]),
          factor,
          0,
        );
      }
    }
  }
  if (!minY.isFinite) minY = 0;
  return SpaceMesh(
    Float32List.fromList(soup),
    Float32List.fromList(colors),
    Float32List.fromList(normalsOut),
    minY,
  );
}

List<double> _factor(List<Map<String, dynamic>> materials, int index) {
  if (index < 0 || index >= materials.length) return const [0.7, 0.7, 0.7];
  final pbr = materials[index]['pbrMetallicRoughness'];
  if (pbr is Map && pbr['baseColorFactor'] is List) {
    final list = (pbr['baseColorFactor'] as List).cast<num>();
    return [list[0].toDouble(), list[1].toDouble(), list[2].toDouble()];
  }
  return const [0.7, 0.7, 0.7];
}

class _MeshVertex {
  final double x, y, z, nx, ny, nz;

  const _MeshVertex(this.x, this.y, this.z, this.nx, this.ny, this.nz);
}

_MeshVertex _meshVertex(
    Float32List positions, Float32List? normals, int index) {
  final at = index * 3;
  return _MeshVertex(
    positions[at],
    positions[at + 1],
    positions[at + 2],
    normals?[at] ?? 0,
    normals?[at + 1] ?? 0,
    normals?[at + 2] ?? 0,
  );
}

_MeshVertex _midpoint(_MeshVertex a, _MeshVertex b) {
  var nx = a.nx + b.nx;
  var ny = a.ny + b.ny;
  var nz = a.nz + b.nz;
  final length = math.sqrt(nx * nx + ny * ny + nz * nz);
  if (length < 1e-8) {
    nx = a.nx;
    ny = a.ny;
    nz = a.nz;
  } else {
    nx /= length;
    ny /= length;
    nz /= length;
  }
  return _MeshVertex(
    (a.x + b.x) * 0.5,
    (a.y + b.y) * 0.5,
    (a.z + b.z) * 0.5,
    nx,
    ny,
    nz,
  );
}

void _split(
  List<double> soup,
  List<double> normals,
  List<double> colors,
  _MeshVertex a,
  _MeshVertex b,
  _MeshVertex c,
  List<double> rgb,
  int depth,
) {
  var va = a;
  var vb = b;
  var vc = c;
  final nLen = math.sqrt(va.nx * va.nx + va.ny * va.ny + va.nz * va.nz);
  if (nLen < 1e-8) {
    final ux = vb.x - va.x, uy = vb.y - va.y, uz = vb.z - va.z;
    final vx = vc.x - va.x, vy = vc.y - va.y, vz = vc.z - va.z;
    var nx = uy * vz - uz * vy;
    var ny = uz * vx - ux * vz;
    var nz = ux * vy - uy * vx;
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (length > 1e-8) {
      nx /= length;
      ny /= length;
      nz /= length;
    } else {
      nx = 0;
      ny = 1;
      nz = 0;
    }
    va = _MeshVertex(va.x, va.y, va.z, nx, ny, nz);
    vb = _MeshVertex(vb.x, vb.y, vb.z, nx, ny, nz);
    vc = _MeshVertex(vc.x, vc.y, vc.z, nx, ny, nz);
  }

  double edge(_MeshVertex p, _MeshVertex q) {
    final dx = p.x - q.x, dy = p.y - q.y, dz = p.z - q.z;
    return dx * dx + dy * dy + dz * dz;
  }

  final e0 = edge(va, vb);
  final e1 = edge(vb, vc);
  final e2 = edge(vc, va);
  if (depth < 5 && (e0 > 36 || e1 > 36 || e2 > 36)) {
    if (e0 >= e1 && e0 >= e2) {
      final mid = _midpoint(va, vb);
      _split(soup, normals, colors, va, mid, vc, rgb, depth + 1);
      _split(soup, normals, colors, mid, vb, vc, rgb, depth + 1);
    } else if (e1 >= e2) {
      final mid = _midpoint(vb, vc);
      _split(soup, normals, colors, vb, mid, va, rgb, depth + 1);
      _split(soup, normals, colors, mid, vc, va, rgb, depth + 1);
    } else {
      final mid = _midpoint(vc, va);
      _split(soup, normals, colors, va, vb, mid, rgb, depth + 1);
      _split(soup, normals, colors, mid, vb, vc, rgb, depth + 1);
    }
    return;
  }
  soup.addAll([va.x, va.y, va.z, vb.x, vb.y, vb.z, vc.x, vc.y, vc.z]);
  normals
      .addAll([va.nx, va.ny, va.nz, vb.nx, vb.ny, vb.nz, vc.nx, vc.ny, vc.nz]);
  colors.addAll(rgb);
}
