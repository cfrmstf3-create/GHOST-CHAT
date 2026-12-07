import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'space_raster.dart';

class CharacterRig {
  CharacterRig._(
      this._bind,
      this._joints,
      this._weights,
      this._tris,
      this._colors,
      this._restT,
      this._restR,
      this._restS,
      this._parent,
      this._jointNodes,
      this._order,
      this._ibm,
      this._clips,
      this._rootNode);

  static CharacterRig? _cached;

  final Float32List _bind;
  final Uint16List _joints;
  final Float32List _weights;
  final Uint32List _tris;
  final Float32List _colors;
  final Float32List _restT;
  final Float32List _restR;
  final Float32List _restS;
  final Int32List _parent;
  final Int32List _jointNodes;
  final Int32List _order;
  final Float32List _ibm;
  final Map<String, _Clip> _clips;
  final int _rootNode;

  static Future<CharacterRig> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final rig = await _parse('assets/world/character.glb');
    _cached = rig;
    return rig;
  }

  CharacterInstance spawn() {
    return CharacterInstance._(
      this,
      SpaceMesh(
        Float32List(_tris.length * 3),
        _colors,
        Float32List(_tris.length * 3),
        0,
      ),
      Float32List(_bind.length),
      Float32List(_restT.length),
      Float32List(_restR.length),
      Float32List(_restS.length),
      Float32List(_jointNodes.length * 16),
      Float32List(_jointNodes.length * 16),
      Float32List(16),
    );
  }

  static Future<CharacterRig> _parse(String asset) async {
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
      final chunk = Uint8List.sublistView(data, offset, offset + length);
      offset += length;
      if (type == 0x4E4F534A) {
        json = jsonDecode(utf8.decode(chunk)) as Map<String, dynamic>;
      } else if (type == 0x004E4942) {
        bin = chunk;
      }
    }
    if (json == null || bin == null) {
      throw StateError('karakter okunamadı');
    }
    final views = (json['bufferViews'] as List).cast<Map<String, dynamic>>();
    final accessors = (json['accessors'] as List).cast<Map<String, dynamic>>();
    final nodes = (json['nodes'] as List).cast<Map<String, dynamic>>();
    final bytes = ByteData.sublistView(bin);

    Float32List readFloats(int accessor, int stride) {
      final acc = accessors[accessor];
      final view = views[acc['bufferView'] as int];
      final start =
          (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
      final count = acc['count'] as int;
      final step = view['byteStride'] as int? ?? stride * 4;
      final out = Float32List(count * stride);
      for (var i = 0; i < count; i++) {
        final at = start + i * step;
        for (var c = 0; c < stride; c++) {
          out[i * stride + c] = bytes.getFloat32(at + c * 4, Endian.little);
        }
      }
      return out;
    }

    Uint16List readJoints(int accessor) {
      final acc = accessors[accessor];
      final view = views[acc['bufferView'] as int];
      final start =
          (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
      final count = acc['count'] as int;
      final kind = acc['componentType'] as int;
      final width = kind == 5123 ? 2 : 1;
      final step = view['byteStride'] as int? ?? width * 4;
      final out = Uint16List(count * 4);
      for (var i = 0; i < count; i++) {
        final at = start + i * step;
        for (var c = 0; c < 4; c++) {
          out[i * 4 + c] = kind == 5123
              ? bytes.getUint16(at + c * 2, Endian.little)
              : bytes.getUint8(at + c);
        }
      }
      return out;
    }

    final parent = Int32List(nodes.length)..fillRange(0, nodes.length, -1);
    for (var i = 0; i < nodes.length; i++) {
      final kids = nodes[i]['children'];
      if (kids is! List) continue;
      for (final kid in kids) {
        parent[kid as int] = i;
      }
    }
    final restT = Float32List(nodes.length * 3);
    final restR = Float32List(nodes.length * 4);
    final restS = Float32List(nodes.length * 3);
    var rootNode = 0;
    for (var i = 0; i < nodes.length; i++) {
      final t = nodes[i]['translation'];
      if (t is List && t.length >= 3) {
        restT[i * 3] = (t[0] as num).toDouble();
        restT[i * 3 + 1] = (t[1] as num).toDouble();
        restT[i * 3 + 2] = (t[2] as num).toDouble();
      }
      final r = nodes[i]['rotation'];
      if (r is List && r.length >= 4) {
        restR[i * 4] = (r[0] as num).toDouble();
        restR[i * 4 + 1] = (r[1] as num).toDouble();
        restR[i * 4 + 2] = (r[2] as num).toDouble();
        restR[i * 4 + 3] = (r[3] as num).toDouble();
      } else {
        restR[i * 4 + 3] = 1;
      }
      final s = nodes[i]['scale'];
      if (s is List && s.length >= 3) {
        restS[i * 3] = (s[0] as num).toDouble();
        restS[i * 3 + 1] = (s[1] as num).toDouble();
        restS[i * 3 + 2] = (s[2] as num).toDouble();
      } else {
        restS[i * 3] = 1;
        restS[i * 3 + 1] = 1;
        restS[i * 3 + 2] = 1;
      }
      if (nodes[i]['name'] == 'Bone') rootNode = i;
    }

    final skin = (json['skins'] as List).cast<Map<String, dynamic>>().first;
    final jointNodes = Int32List.fromList((skin['joints'] as List).cast<int>());
    final nodeToSkin = Int32List(nodes.length)..fillRange(0, nodes.length, -1);
    for (var i = 0; i < jointNodes.length; i++) {
      nodeToSkin[jointNodes[i]] = i;
    }
    final seen = List<bool>.filled(jointNodes.length, false);
    final orderList = <int>[];
    void visit(int skinIndex) {
      if (seen[skinIndex]) return;
      final parentNode = parent[jointNodes[skinIndex]];
      if (parentNode >= 0) {
        final parentSkin = nodeToSkin[parentNode];
        if (parentSkin >= 0) visit(parentSkin);
      }
      seen[skinIndex] = true;
      orderList.add(skinIndex);
    }

    for (var i = 0; i < jointNodes.length; i++) {
      visit(i);
    }
    final order = Int32List.fromList(orderList);
    final restWorld = Float32List(jointNodes.length * 16);
    final local = Float32List(16);
    for (final joint in order) {
      final node = jointNodes[joint];
      _compose(
        local,
        0,
        restT[node * 3],
        restT[node * 3 + 1],
        restT[node * 3 + 2],
        restR[node * 4],
        restR[node * 4 + 1],
        restR[node * 4 + 2],
        restR[node * 4 + 3],
        restS[node * 3],
        restS[node * 3 + 1],
        restS[node * 3 + 2],
      );
      final parentNode = parent[node];
      final parentSkin = parentNode >= 0 ? nodeToSkin[parentNode] : -1;
      if (parentSkin >= 0) {
        _mul(restWorld, joint * 16, restWorld, parentSkin * 16, local, 0);
      } else {
        restWorld.setRange(joint * 16, joint * 16 + 16, local);
      }
    }
    final ibm = Float32List(jointNodes.length * 16);
    for (var joint = 0; joint < jointNodes.length; joint++) {
      _invert(restWorld, joint * 16, ibm, joint * 16);
    }

    final clips = <String, _Clip>{};
    for (final anim
        in (json['animations'] as List).cast<Map<String, dynamic>>()) {
      final name = anim['name'] as String? ?? '';
      if (name != 'Idle' &&
          name != 'Walk' &&
          name != 'Run' &&
          name != 'SitDown') {
        continue;
      }
      final samplers = (anim['samplers'] as List).cast<Map<String, dynamic>>();
      final translation = List<_Track?>.filled(nodes.length, null);
      final rotation = List<_Track?>.filled(nodes.length, null);
      final scale = List<_Track?>.filled(nodes.length, null);
      var duration = 0.0;
      for (final channel
          in (anim['channels'] as List).cast<Map<String, dynamic>>()) {
        final target = channel['target'] as Map<String, dynamic>;
        final node = target['node'] as int;
        final path = target['path'] as String;
        final sampler = samplers[channel['sampler'] as int];
        final times = readFloats(sampler['input'] as int, 1);
        final stride = path == 'rotation' ? 4 : 3;
        final values = readFloats(sampler['output'] as int, stride);
        if (times.isNotEmpty && times.last > duration) duration = times.last;
        final track = _Track(times, values);
        if (path == 'translation') translation[node] = track;
        if (path == 'rotation') rotation[node] = track;
        if (path == 'scale') scale[node] = track;
      }
      clips[name] = _Clip(duration, translation, rotation, scale);
    }

    final materials =
        (json['materials'] as List?)?.cast<Map<String, dynamic>>() ??
            const <Map<String, dynamic>>[];
    final bind = <double>[];
    final joints = <int>[];
    final weights = <double>[];
    final tris = <int>[];
    final colors = <double>[];
    for (final mesh in (json['meshes'] as List).cast<Map<String, dynamic>>()) {
      for (final prim
          in (mesh['primitives'] as List).cast<Map<String, dynamic>>()) {
        final attrs = prim['attributes'] as Map<String, dynamic>;
        final pos = readFloats(attrs['POSITION'] as int, 3);
        final joint = readJoints(attrs['JOINTS_0'] as int);
        final weight = readFloats(attrs['WEIGHTS_0'] as int, 4);
        final base = bind.length ~/ 3;
        bind.addAll(pos);
        joints.addAll(joint);
        weights.addAll(weight);
        final idx = _indices(accessors, views, bytes, prim['indices'] as int);
        final rgb = _factor(materials, prim['material'] as int? ?? 0);
        for (var t = 0; t < idx.length; t += 3) {
          tris.add(base + idx[t]);
          tris.add(base + idx[t + 1]);
          tris.add(base + idx[t + 2]);
          colors.addAll(rgb);
        }
      }
    }

    return CharacterRig._(
      Float32List.fromList(bind),
      Uint16List.fromList(joints),
      Float32List.fromList(weights),
      Uint32List.fromList(tris),
      Float32List.fromList(colors),
      restT,
      restR,
      restS,
      parent,
      jointNodes,
      order,
      ibm,
      clips,
      rootNode,
    );
  }
}

class CharacterInstance {
  CharacterInstance._(
    this._rig,
    this.mesh,
    this._skinned,
    this._tr,
    this._rot,
    this._sc,
    this._world,
    this._skin,
    this._local,
  );

  final CharacterRig _rig;
  final SpaceMesh mesh;
  final Float32List _skinned;
  final Float32List _tr;
  final Float32List _rot;
  final Float32List _sc;
  final Float32List _world;
  final Float32List _skin;
  final Float32List _local;

  void pose({required String clip, required double time, bool loop = true}) {
    _evaluate(clip, time, loop);
    final soup = mesh.soup;
    final bind = _rig._bind;
    final joints = _rig._joints;
    final weights = _rig._weights;
    final tris = _rig._tris;
    final skin = _skin;
    var minY = double.infinity;
    for (var v = 0; v < bind.length ~/ 3; v++) {
      final x = bind[v * 3];
      final y = bind[v * 3 + 1];
      final z = bind[v * 3 + 2];
      var ox = 0.0;
      var oy = 0.0;
      var oz = 0.0;
      var wsum = 0.0;
      for (var k = 0; k < 4; k++) {
        final w = weights[v * 4 + k];
        if (w <= 0) continue;
        final m = joints[v * 4 + k] * 16;
        ox += w *
            (skin[m] * x + skin[m + 4] * y + skin[m + 8] * z + skin[m + 12]);
        oy += w *
            (skin[m + 1] * x +
                skin[m + 5] * y +
                skin[m + 9] * z +
                skin[m + 13]);
        oz += w *
            (skin[m + 2] * x +
                skin[m + 6] * y +
                skin[m + 10] * z +
                skin[m + 14]);
        wsum += w;
      }
      if (wsum > 1e-5) {
        ox /= wsum;
        oy /= wsum;
        oz /= wsum;
      }
      if (wsum < 1e-5) {
        ox = x;
        oy = y;
        oz = z;
      }
      _skinned[v * 3] = ox;
      _skinned[v * 3 + 1] = oy;
      _skinned[v * 3 + 2] = oz;
      if (oy < minY) minY = oy;
    }
    if (!minY.isFinite) minY = 0;
    for (var t = 0; t < tris.length; t++) {
      final v = tris[t] * 3;
      soup[t * 3] = _skinned[v];
      soup[t * 3 + 1] = _skinned[v + 1] - minY;
      soup[t * 3 + 2] = _skinned[v + 2];
    }
    final normals = mesh.normals;
    for (var t = 0; t < tris.length; t += 3) {
      final a = t * 3;
      final b = a + 3;
      final c = a + 6;
      final ux = soup[b] - soup[a];
      final uy = soup[b + 1] - soup[a + 1];
      final uz = soup[b + 2] - soup[a + 2];
      final vx = soup[c] - soup[a];
      final vy = soup[c + 1] - soup[a + 1];
      final vz = soup[c + 2] - soup[a + 2];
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
      for (var vertex = 0; vertex < 3; vertex++) {
        final offset = a + vertex * 3;
        normals[offset] = nx;
        normals[offset + 1] = ny;
        normals[offset + 2] = nz;
      }
    }
  }

  double restGap() {
    _evaluate('', 0, false);
    final bind = _rig._bind;
    final joints = _rig._joints;
    final weights = _rig._weights;
    final skin = _skin;
    var max = 0.0;
    final count = math.min(bind.length ~/ 3, 400);
    for (var v = 0; v < count; v++) {
      final x = bind[v * 3];
      final y = bind[v * 3 + 1];
      final z = bind[v * 3 + 2];
      var ox = 0.0;
      var oy = 0.0;
      var oz = 0.0;
      for (var k = 0; k < 4; k++) {
        final w = weights[v * 4 + k];
        if (w <= 0) continue;
        final m = joints[v * 4 + k] * 16;
        ox += w *
            (skin[m] * x + skin[m + 4] * y + skin[m + 8] * z + skin[m + 12]);
        oy += w *
            (skin[m + 1] * x +
                skin[m + 5] * y +
                skin[m + 9] * z +
                skin[m + 13]);
        oz += w *
            (skin[m + 2] * x +
                skin[m + 6] * y +
                skin[m + 10] * z +
                skin[m + 14]);
      }
      max = math.max(max, (ox - x).abs());
      max = math.max(max, (oy - y).abs());
      max = math.max(max, (oz - z).abs());
    }
    return max;
  }

  void _evaluate(String name, double time, bool loop) {
    _tr.setAll(0, _rig._restT);
    _rot.setAll(0, _rig._restR);
    _sc.setAll(0, _rig._restS);
    final clip = _rig._clips[name];
    if (clip != null && clip.duration > 0) {
      var t = time;
      if (loop) {
        t = t % clip.duration;
        if (t < 0) t += clip.duration;
      } else if (t > clip.duration) {
        t = clip.duration;
      }
      for (var n = 0; n < clip.translation.length; n++) {
        final track = clip.translation[n];
        if (track != null) _apply3(_tr, n, track, t);
        final rot = clip.rotation[n];
        if (rot != null) _apply4(_rot, n, rot, t);
        final scale = clip.scale[n];
        if (scale != null) _apply3(_sc, n, scale, t);
      }
      final root = _rig._rootNode;
      _tr[root * 3] = _rig._restT[root * 3];
      _tr[root * 3 + 2] = _rig._restT[root * 3 + 2];
    }
    final order = _rig._order;
    final nodes = _rig._jointNodes;
    final parent = _rig._parent;
    for (final joint in order) {
      final node = nodes[joint];
      _compose(
        _local,
        0,
        _tr[node * 3],
        _tr[node * 3 + 1],
        _tr[node * 3 + 2],
        _rot[node * 4],
        _rot[node * 4 + 1],
        _rot[node * 4 + 2],
        _rot[node * 4 + 3],
        _sc[node * 3],
        _sc[node * 3 + 1],
        _sc[node * 3 + 2],
      );
      final parentNode = parent[node];
      final parentSkin = parentNode >= 0 ? _skinIndex(parentNode) : -1;
      if (parentSkin >= 0) {
        _mul(_world, joint * 16, _world, parentSkin * 16, _local, 0);
      } else {
        _world.setRange(joint * 16, joint * 16 + 16, _local);
      }
      _mul(_skin, joint * 16, _world, joint * 16, _rig._ibm, joint * 16);
    }
  }

  int _skinIndex(int node) {
    final nodes = _rig._jointNodes;
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i] == node) return i;
    }
    return -1;
  }
}

class _Clip {
  const _Clip(this.duration, this.translation, this.rotation, this.scale);
  final double duration;
  final List<_Track?> translation;
  final List<_Track?> rotation;
  final List<_Track?> scale;
}

class _Track {
  const _Track(this.times, this.values);
  final Float32List times;
  final Float32List values;
}

void _apply3(Float32List dst, int node, _Track track, double time) {
  final (lo, hi, u) = _keys(track.times, time);
  final a = lo * 3;
  final b = hi * 3;
  dst[node * 3] = track.values[a] + (track.values[b] - track.values[a]) * u;
  dst[node * 3 + 1] =
      track.values[a + 1] + (track.values[b + 1] - track.values[a + 1]) * u;
  dst[node * 3 + 2] =
      track.values[a + 2] + (track.values[b + 2] - track.values[a + 2]) * u;
}

void _apply4(Float32List dst, int node, _Track track, double time) {
  final (lo, hi, u) = _keys(track.times, time);
  var ax = track.values[lo * 4];
  var ay = track.values[lo * 4 + 1];
  var az = track.values[lo * 4 + 2];
  var aw = track.values[lo * 4 + 3];
  var bx = track.values[hi * 4];
  var by = track.values[hi * 4 + 1];
  var bz = track.values[hi * 4 + 2];
  var bw = track.values[hi * 4 + 3];
  if (ax * bx + ay * by + az * bz + aw * bw < 0) {
    bx = -bx;
    by = -by;
    bz = -bz;
    bw = -bw;
  }
  var x = ax + (bx - ax) * u;
  var y = ay + (by - ay) * u;
  var z = az + (bz - az) * u;
  var w = aw + (bw - aw) * u;
  final len = math.sqrt(x * x + y * y + z * z + w * w);
  if (len > 1e-8) {
    x /= len;
    y /= len;
    z /= len;
    w /= len;
  }
  dst[node * 4] = x;
  dst[node * 4 + 1] = y;
  dst[node * 4 + 2] = z;
  dst[node * 4 + 3] = w;
}

(int, int, double) _keys(Float32List times, double time) {
  if (times.length <= 1 || time <= times[0]) return (0, 0, 0);
  if (time >= times.last) return (times.length - 1, times.length - 1, 0);
  var hi = 1;
  while (hi < times.length && times[hi] < time) {
    hi++;
  }
  final lo = hi - 1;
  final span = times[hi] - times[lo];
  final u = span <= 1e-8 ? 0.0 : (time - times[lo]) / span;
  return (lo, hi, u.clamp(0.0, 1.0));
}

void _compose(
  Float32List m,
  int o,
  double tx,
  double ty,
  double tz,
  double x,
  double y,
  double z,
  double w,
  double sx,
  double sy,
  double sz,
) {
  final xx = x * x;
  final yy = y * y;
  final zz = z * z;
  final xy = x * y;
  final xz = x * z;
  final yz = y * z;
  final wx = w * x;
  final wy = w * y;
  final wz = w * z;
  m[o] = (1 - 2 * (yy + zz)) * sx;
  m[o + 1] = (2 * (xy + wz)) * sx;
  m[o + 2] = (2 * (xz - wy)) * sx;
  m[o + 3] = 0;
  m[o + 4] = (2 * (xy - wz)) * sy;
  m[o + 5] = (1 - 2 * (xx + zz)) * sy;
  m[o + 6] = (2 * (yz + wx)) * sy;
  m[o + 7] = 0;
  m[o + 8] = (2 * (xz + wy)) * sz;
  m[o + 9] = (2 * (yz - wx)) * sz;
  m[o + 10] = (1 - 2 * (xx + yy)) * sz;
  m[o + 11] = 0;
  m[o + 12] = tx;
  m[o + 13] = ty;
  m[o + 14] = tz;
  m[o + 15] = 1;
}

void _invert(Float32List m, int o, Float32List out, int d) {
  final a00 = m[o], a01 = m[o + 1], a02 = m[o + 2], a03 = m[o + 3];
  final a10 = m[o + 4], a11 = m[o + 5], a12 = m[o + 6], a13 = m[o + 7];
  final a20 = m[o + 8], a21 = m[o + 9], a22 = m[o + 10], a23 = m[o + 11];
  final a30 = m[o + 12], a31 = m[o + 13], a32 = m[o + 14], a33 = m[o + 15];
  final b00 = a00 * a11 - a01 * a10;
  final b01 = a00 * a12 - a02 * a10;
  final b02 = a00 * a13 - a03 * a10;
  final b03 = a01 * a12 - a02 * a11;
  final b04 = a01 * a13 - a03 * a11;
  final b05 = a02 * a13 - a03 * a12;
  final b06 = a20 * a31 - a21 * a30;
  final b07 = a20 * a32 - a22 * a30;
  final b08 = a20 * a33 - a23 * a30;
  final b09 = a21 * a32 - a22 * a31;
  final b10 = a21 * a33 - a23 * a31;
  final b11 = a22 * a33 - a23 * a32;
  var det =
      b00 * b11 - b01 * b10 + b02 * b09 + b03 * b08 - b04 * b07 + b05 * b06;
  if (det.abs() < 1e-12) {
    for (var i = 0; i < 16; i++) {
      out[d + i] = i % 5 == 0 ? 1 : 0;
    }
    return;
  }
  det = 1.0 / det;
  out[d] = (a11 * b11 - a12 * b10 + a13 * b09) * det;
  out[d + 1] = (a02 * b10 - a01 * b11 - a03 * b09) * det;
  out[d + 2] = (a31 * b05 - a32 * b04 + a33 * b03) * det;
  out[d + 3] = (a22 * b04 - a21 * b05 - a23 * b03) * det;
  out[d + 4] = (a12 * b08 - a10 * b11 - a13 * b07) * det;
  out[d + 5] = (a00 * b11 - a02 * b08 + a03 * b07) * det;
  out[d + 6] = (a32 * b02 - a30 * b05 - a33 * b01) * det;
  out[d + 7] = (a20 * b05 - a22 * b02 + a23 * b01) * det;
  out[d + 8] = (a10 * b10 - a11 * b08 + a13 * b06) * det;
  out[d + 9] = (a01 * b08 - a00 * b10 - a03 * b06) * det;
  out[d + 10] = (a30 * b04 - a31 * b02 + a33 * b00) * det;
  out[d + 11] = (a21 * b02 - a20 * b04 - a23 * b00) * det;
  out[d + 12] = (a11 * b07 - a10 * b09 - a12 * b06) * det;
  out[d + 13] = (a00 * b09 - a01 * b07 + a02 * b06) * det;
  out[d + 14] = (a31 * b01 - a30 * b03 - a32 * b00) * det;
  out[d + 15] = (a20 * b03 - a21 * b01 + a22 * b00) * det;
}

void _mul(
    Float32List out, int oi, Float32List a, int ai, Float32List b, int bi) {
  for (var c = 0; c < 4; c++) {
    final b0 = b[bi + c * 4];
    final b1 = b[bi + c * 4 + 1];
    final b2 = b[bi + c * 4 + 2];
    final b3 = b[bi + c * 4 + 3];
    out[oi + c * 4] =
        a[ai] * b0 + a[ai + 4] * b1 + a[ai + 8] * b2 + a[ai + 12] * b3;
    out[oi + c * 4 + 1] =
        a[ai + 1] * b0 + a[ai + 5] * b1 + a[ai + 9] * b2 + a[ai + 13] * b3;
    out[oi + c * 4 + 2] =
        a[ai + 2] * b0 + a[ai + 6] * b1 + a[ai + 10] * b2 + a[ai + 14] * b3;
    out[oi + c * 4 + 3] =
        a[ai + 3] * b0 + a[ai + 7] * b1 + a[ai + 11] * b2 + a[ai + 15] * b3;
  }
}

List<int> _indices(
  List<Map<String, dynamic>> accessors,
  List<Map<String, dynamic>> views,
  ByteData bytes,
  int accessor,
) {
  final acc = accessors[accessor];
  final view = views[acc['bufferView'] as int];
  final start =
      (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
  final count = acc['count'] as int;
  final kind = acc['componentType'] as int;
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

List<double> _factor(List<Map<String, dynamic>> materials, int index) {
  if (index < 0 || index >= materials.length) return const [0.7, 0.7, 0.7];
  final pbr = materials[index]['pbrMetallicRoughness'];
  if (pbr is Map && pbr['baseColorFactor'] is List) {
    final list = (pbr['baseColorFactor'] as List).cast<num>();
    return [list[0].toDouble(), list[1].toDouble(), list[2].toDouble()];
  }
  return const [0.7, 0.7, 0.7];
}
