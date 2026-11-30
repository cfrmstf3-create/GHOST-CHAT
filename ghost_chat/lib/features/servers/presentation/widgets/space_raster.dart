// Flutter 3.50 marks material.dart deprecated; the rest of the app still uses it.
// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart';

/// Low-poly room drawn by Flutter itself. Filament's shader on this machine
/// paints ordinary surfaces black, so the room no longer goes through it.
class SpaceMesh {
  final Float32List soup;
  final Float32List color;
  final double minY;

  const SpaceMesh(this.soup, this.color, this.minY);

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
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skyTop, sky, horizon],
          stops: const [0, 0.55, 1],
        ).createShader(Offset.zero & size),
    );
    if (hearth != null) {
      canvas.drawCircle(
        Offset(size.width * 0.72, size.height * 0.16),
        size.shortestSide * 0.08,
        Paint()
          ..color = const Color(0x66FFD2A0)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
      );
    }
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
        final shade = _shade(ax, ay, az, bx, by, bz, cx, cy, cz);
        final wx = (ax + bx + cx) / 3;
        final wy = (ay + by + cy) / 3;
        final wz = (az + bz + cz) / 3;
        final tint = _tint(
          color[t * 3],
          color[t * 3 + 1],
          color[t * 3 + 2],
          shade,
          wx,
          wy,
          wz,
          object.layer == 0,
        );
        final bucket = layers[object.layer.clamp(0, 2)];
        cam.add(ax, ay, az, bx, by, bz, cx, cy, cz, tint, horizon, bucket);
      }
    }
    for (final batch in layers) {
      if (batch.isEmpty) continue;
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
        (i) => batch[i ~/ 3].color,
        growable: false,
      );
      canvas.drawVertices(
        ui.Vertices(ui.VertexMode.triangles, points, colors: colors),
        BlendMode.srcOver,
        Paint(),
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
    r *= shade;
    g *= shade;
    b *= shade;
    if (ground) {
      final n = _noise(x, z);
      r *= 0.78 + n * 0.34;
      g *= 0.74 + n * 0.4;
      b *= 0.7 + n * 0.22;
      final fire = hearth;
      if (fire != null) {
        final dx = x - fire.$1;
        final dz = z - fire.$3;
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist < 3.6) {
          final k = 1 - dist / 3.6;
          r = r * (1 - k) + 0.42 * k;
          g = g * (1 - k) + 0.24 * k;
          b = b * (1 - k) + 0.1 * k;
        }
      }
      for (final spot in shadows) {
        final dx = x - spot.$1;
        final dz = z - spot.$2;
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist < 1.35) {
          final k = 1 - dist / 1.35;
          final dim = 1 - 0.42 * k;
          r *= dim;
          g *= dim;
          b *= dim;
        }
      }
    }
    final fire = hearth;
    if (!ground && fire != null) {
      final dx = x - fire.$1;
      final dy = y - fire.$2;
      final dz = z - fire.$3;
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist < 6.5) {
        final k = 1 - dist / 6.5;
        r += 0.5 * k;
        g += 0.18 * k;
        b += 0.04 * k;
      }
    }
    return (r, g, b);
  }

  @override
  bool shouldRepaint(SpacePainter oldDelegate) => true;
}

class _DrawTri {
  final double ax, ay, bx, by, cx, cy, depth;
  final Color color;
  const _DrawTri(this.ax, this.ay, this.bx, this.by, this.cx, this.cy,
      this.depth, this.color);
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
    (double, double, double) linear,
    Color horizon,
    List<_DrawTri> out,
  ) {
    final poly = _clipNear([
      _cz(ax, ay, az),
      _cz(bx, by, bz),
      _cz(cx, cy, cz),
    ]);
    if (poly.length < 3) return;
    final p0 = _project(poly[0]);
    for (var i = 1; i < poly.length - 1; i++) {
      final p1 = _project(poly[i]);
      final p2 = _project(poly[i + 1]);
      final depth = (poly[0].z + poly[i].z + poly[i + 1].z) / 3;
      final fog = ((depth - 8) / 22).clamp(0.0, 0.72);
      final color = Color.lerp(_srgb(linear.$1, linear.$2, linear.$3), horizon, fog)!;
      out.add(_DrawTri(p0.dx, p0.dy, p1.dx, p1.dy, p2.dx, p2.dy, depth, color));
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

List<Vector3> _clipNear(List<Vector3> polygon) {
  const near = 0.25;
  final out = <Vector3>[];
  for (var i = 0; i < polygon.length; i++) {
    final a = polygon[i];
    final b = polygon[(i + 1) % polygon.length];
    final aIn = a.z >= near;
    final bIn = b.z >= near;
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

Vector3 _hit(Vector3 a, Vector3 b, double near) {
  final t = (near - a.z) / (b.z - a.z);
  return a + (b - a) * t;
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

double _shade(
  double ax,
  double ay,
  double az,
  double bx,
  double by,
  double bz,
  double cx,
  double cy,
  double cz,
) {
  final ux = bx - ax, uy = by - ay, uz = bz - az;
  final vx = cx - ax, vy = cy - ay, vz = cz - az;
  var nx = uy * vz - uz * vy;
  var ny = uz * vx - ux * vz;
  var nz = ux * vy - uy * vx;
  final len = math.sqrt(nx * nx + ny * ny + nz * nz);
  if (len < 1e-8) return 0.7;
  nx /= len;
  ny /= len;
  nz /= len;
  final nd = (nx * _lightX + ny * _lightY + nz * _lightZ).abs();
  return 0.42 + 0.58 * nd;
}

double _noise(double x, double z) {
  final n = math.sin(x * 12.9898 + z * 78.233) * 43758.5453;
  return n - n.floor();
}

Color _srgb(double r, double g, double b) {
  int ch(double linear) {
    final c = linear.clamp(0.0, 1.0);
    final s = c <= 0.0031308
        ? c * 12.92
        : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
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
  final materials = (json['materials'] as List?)?.cast<Map<String, dynamic>>() ??
      const <Map<String, dynamic>>[];
  final soup = <double>[];
  final colors = <double>[];
  var minY = double.infinity;

  Float32List xyzOf(int accessor) {
    final acc = accessors[accessor];
    final view = views[acc['bufferView'] as int];
    final start = (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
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

  List<int> idxOf(int accessor) {
    final acc = accessors[accessor];
    final view = views[acc['bufferView'] as int];
    final start = (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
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
    for (final prim in (mesh['primitives'] as List).cast<Map<String, dynamic>>()) {
      final attrs = prim['attributes'] as Map<String, dynamic>;
      final xyz = xyzOf(attrs['POSITION'] as int);
      final idx = idxOf(prim['indices'] as int);
      final matIndex = prim['material'] as int? ?? 0;
      final factor = _factor(materials, matIndex);
      for (var t = 0; t < idx.length; t += 3) {
        _split(
          soup,
          colors,
          xyz,
          idx[t] * 3,
          idx[t + 1] * 3,
          idx[t + 2] * 3,
          factor,
          0,
        );
      }
    }
  }
  if (!minY.isFinite) minY = 0;
  return SpaceMesh(Float32List.fromList(soup), Float32List.fromList(colors), minY);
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

void _split(
  List<double> soup,
  List<double> colors,
  Float32List xyz,
  int a,
  int b,
  int c,
  List<double> rgb,
  int depth,
) {
  final ax = xyz[a], ay = xyz[a + 1], az = xyz[a + 2];
  final bx = xyz[b], by = xyz[b + 1], bz = xyz[b + 2];
  final cx = xyz[c], cy = xyz[c + 1], cz = xyz[c + 2];
  double edge(double x0, double y0, double z0, double x1, double y1, double z1) {
    final dx = x1 - x0, dy = y1 - y0, dz = z1 - z0;
    return dx * dx + dy * dy + dz * dz;
  }

  final e0 = edge(ax, ay, az, bx, by, bz);
  final e1 = edge(bx, by, bz, cx, cy, cz);
  final e2 = edge(cx, cy, cz, ax, ay, az);
  if (depth < 5 && (e0 > 36 || e1 > 36 || e2 > 36)) {
    if (e0 >= e1 && e0 >= e2) {
      final mx = (ax + bx) / 2, my = (ay + by) / 2, mz = (az + bz) / 2;
      _splitMid(soup, colors, xyz, ax, ay, az, mx, my, mz, cx, cy, cz, rgb, depth);
      _splitMid(soup, colors, xyz, mx, my, mz, bx, by, bz, cx, cy, cz, rgb, depth);
    } else if (e1 >= e2) {
      final mx = (bx + cx) / 2, my = (by + cy) / 2, mz = (bz + cz) / 2;
      _splitMid(soup, colors, xyz, bx, by, bz, mx, my, mz, ax, ay, az, rgb, depth);
      _splitMid(soup, colors, xyz, mx, my, mz, cx, cy, cz, ax, ay, az, rgb, depth);
    } else {
      final mx = (cx + ax) / 2, my = (cy + ay) / 2, mz = (cz + az) / 2;
      _splitMid(soup, colors, xyz, cx, cy, cz, mx, my, mz, bx, by, bz, rgb, depth);
      _splitMid(soup, colors, xyz, mx, my, mz, ax, ay, az, bx, by, bz, rgb, depth);
    }
    return;
  }
  soup.addAll([ax, ay, az, bx, by, bz, cx, cy, cz]);
  colors.addAll(rgb);
}

void _splitMid(
  List<double> soup,
  List<double> colors,
  Float32List xyz,
  double ax,
  double ay,
  double az,
  double bx,
  double by,
  double bz,
  double cx,
  double cy,
  double cz,
  List<double> rgb,
  int depth,
) {
  final scratch = Float32List.fromList([ax, ay, az, bx, by, bz, cx, cy, cz]);
  _split(soup, colors, scratch, 0, 3, 6, rgb, depth + 1);
}
