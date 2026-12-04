// Flutter 3.50 marks material.dart deprecated; the rest of the app still uses it.
// ignore_for_file: deprecated_member_use

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;

import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/voice_mesh_service.dart';
import 'character_anim.dart';
import 'space_raster.dart';
import 'unity_room_stub.dart' if (dart.library.io) 'unity_room.dart';

class VoiceSpaceScene extends StatefulWidget {
  final String mapId;
  final GhostUserModel user;
  final List<VoicePeerState> peers;
  final bool muted;

  const VoiceSpaceScene({
    super.key,
    required this.mapId,
    required this.user,
    required this.peers,
    required this.muted,
  });

  @override
  State<VoiceSpaceScene> createState() => _VoiceSpaceSceneState();
}

class _Spot {
  final double x;
  final double z;
  const _Spot(this.x, this.z);
}

class _Prop {
  final String file;
  final double x;
  final double z;
  final double yaw;
  final double pitch;
  final double lift;
  final bool bob;
  const _Prop(
    this.file,
    this.x,
    this.z,
    this.yaw, {
    this.pitch = 0,
    this.lift = 0,
    this.bob = false,
  });
}

_Prop _m(
  String file,
  double x,
  double z,
  double yaw, {
  double pitch = 0,
  double lift = 0,
  bool bob = false,
}) {
  return _Prop(file, x, z, yaw, pitch: pitch, lift: lift, bob: bob);
}

(double, double) _hub(String id) {
  switch (id) {
    case 'raki':
      return (0, 0.2);
    case 'camp':
    case 'grill':
    case 'library':
      return (0, 0);
    default:
      return (0, 16);
  }
}

double _yawTo(String id, double x, double z) {
  final hub = _hub(id);
  return math.atan2(hub.$1 - x, hub.$2 - z);
}

List<_Spot> _ring(double z, double radius, int count) {
  return [
    for (var i = 0; i < count; i++)
      _Spot(
        math.sin(i * math.pi * 2 / count) * radius,
        z + math.cos(i * math.pi * 2 / count) * radius,
      ),
  ];
}

List<_Prop> _around(String id, String file, double z, double radius, int count) {
  return [
    for (final spot in _ring(z, radius, count))
      _m(file, spot.x, spot.z, _yawTo(id, spot.x, spot.z)),
  ];
}

(double, double, double) _spawn(String id) {
  switch (id) {
    case 'raki':
      return (0, 2.5, math.pi);
    case 'library':
      return (0, 2.6, math.pi);
    case 'camp':
    case 'grill':
      return (0, 3.6, math.pi);
    default:
      return (0, 5.4, 0);
  }
}

String voiceWorldTitle(String id) {
  switch (id) {
    case 'camp':
      return 'Kamp ateşi';
    case 'library':
      return 'Kütüphane';
    case 'grill':
      return 'Mangal';
    case 'raki':
      return 'Rakı masası';
    default:
      return 'Balık iskelesi';
  }
}

List<_Spot> _seats(String id) {
  switch (id) {
    case 'camp':
      return _ring(0, 2.25, 6);
    case 'library':
      return _ring(0, 1.55, 6);
    case 'grill':
      return _ring(0, 2.35, 6);
    case 'raki':
      return _ring(0.2, 1.5, 6);
    default:
      return const [
        _Spot(-0.42, 2.4),
        _Spot(0.42, 2.4),
        _Spot(-0.42, 4.2),
        _Spot(0.42, 4.2),
        _Spot(-0.42, 6.0),
        _Spot(0.42, 6.0),
      ];
  }
}

List<_Prop> _props(String id) {
  switch (id) {
    case 'camp':
      return [
        _m('kit_grass', 0, 0, 0),
        _m('kit_fire', 0, 0, 0.2),
        ..._around('camp', 'kit_log', 0, 2.25, 6),
        _m('kit_rock', 1.35, 1.15, 0.4),
        _m('kit_rock', -1.2, -1.35, 1.1),
        _m('kit_pine', -6.4, -4.4, 0.2),
        _m('kit_pine', 6.6, -3.2, 0.7),
        _m('kit_pine', -5.2, 5.6, 0.3),
        _m('kit_pine', 5.8, 5.2, 1.1),
        _m('kit_pine', 0.4, -7.4, 0.5),
        _m('kit_oak', -7.4, 1.4, 0.4),
        _m('kit_oak', 7.6, 0.2, 0.9),
        _m('kit_oak', 2.4, 7.2, 0.2),
      ];
    case 'library':
      return [
        _m('kit_library', 0, 0, 0),
        _m('kit_desk', 0, 0, 0),
        _m('kit_lamp', 0, 0, 0),
        _m('kit_books', -0.22, -0.08, 0.4, lift: 0.78),
        _m('kit_books', 0.26, 0.1, -0.6, lift: 0.78),
        ..._around('library', 'kit_chair', 0, 1.55, 6),
        _m('kit_shelf', -2.2, -7.4, 0),
        _m('kit_shelf', 0, -7.4, 0),
        _m('kit_shelf', 2.2, -7.4, 0),
        _m('kit_shelf', -7.4, -1.4, 1.5708),
        _m('kit_shelf', -7.4, 1.8, 1.5708),
        _m('kit_shelf', 7.4, 0.2, -1.5708),
      ];
    case 'grill':
      return [
        _m('kit_grass', 0, 0, 0),
        _m('kit_pit', 0, 0, 0.2),
        ..._around('grill', 'kit_log', 0, 2.35, 6),
        _m('kit_oak', -6.8, 5.4, 0.3),
        _m('kit_oak', 6.6, 4.8, 1.0),
        _m('kit_pine', 7.2, -3.6, 0.4),
        _m('kit_pine', -6.8, -4.6, 0.8),
        _m('kit_rock', 2.3, -1.7, 0.6),
      ];
    case 'raki':
      return [
        _m('kit_tavern', 0, 0.2, 0),
        _m('kit_rug', 0, 0.2, 0),
        _m('kit_table', 0, 0.2, 0),
        _m('kit_lamp', 0, 0.2, 0),
        ..._around('raki', 'kit_chair_red', 0.2, 1.5, 6),
        _m('kit_bottle', 0.1, 0.34, 0.5, lift: 0.78),
        _m('kit_glass', -0.28, 0.08, 0, lift: 0.78),
        _m('kit_glass', 0.28, 0.04, 0.4, lift: 0.78),
        _m('kit_glass', 0.02, 0.5, 0.2, lift: 0.78),
        _m('kit_glass', -0.06, -0.08, 1.2, lift: 0.78),
        _m('kit_plate', -0.16, 0.16, 0.3, lift: 0.78),
      ];
    default:
      return [
        _m('kit_sea', 0, 14, 0),
        _m('kit_sand', 0, 4.2, 0),
        _m('kit_lawn', 0, -1.5, 0),
        _m('kit_pier', 0, 5, 0),
        _m('kit_boat', 2.45, 9.2, 0.35, bob: true),
        _m('kit_rod', 0.7, 5.5, 0.25, pitch: -0.9),
        _m('kit_fish', -2.6, 10.2, 0.7, lift: 0.02, bob: true),
        _m('kit_fish', 1.5, 11.0, -0.4, bob: true),
        _m('kit_palm', -5.4, 2.2, 0.2),
        _m('kit_palm', 6.0, 1.4, 1.0),
        _m('kit_oak', 8.4, -1.6, 0.5),
        _m('kit_rock', -3.4, 3.2, 0.3),
        _m('kit_rock', 3.6, 2.6, 0.8),
      ];
  }
}

class _VoiceSpaceSceneState extends State<VoiceSpaceScene>
    with SingleTickerProviderStateMixin {
  static const _personScale = 1.72 / 3.33;

  late final Ticker _ticker;
  final FocusNode _keys = FocusNode();
  Duration _prev = Duration.zero;
  final Map<String, SpaceMesh> _meshes = {};
  double _time = 0;
  double _x = 0;
  double _z = 3.4;
  double _tx = 0;
  double _tz = 3.4;
  double _face = 0;
  double _orbit = 0.35;
  int _seat = -1;
  DateTime? _lastPublish;
  UnityRoom? _unity;
  ui.Image? _frame;
  String _peerSig = '';
  CharacterRig? _rig;
  final List<CharacterInstance> _cast = [];
  final Map<String, (double, double)> _peerAt = {};
  int _gait = 0;

  double get _xLimit => 7.3;
  double get _zMin => widget.mapId == 'fish' ? -5.2 : -7.3;
  double get _zMax => widget.mapId == 'fish' ? 9.6 : 7.3;

  @override
  void initState() {
    super.initState();
    final mesh = VoiceMeshService.instance;
    final fresh = (mesh.placeX - 0.5).abs() < 0.02 &&
        (mesh.placeY - 0.78).abs() < 0.02 &&
        mesh.placeSeat < 0;
    if (fresh) {
      final spot = _spawn(widget.mapId);
      _x = spot.$1;
      _z = spot.$2;
      _face = spot.$3;
    } else {
      _x = mesh.placeX * 12 - 6;
      _z = mesh.placeY * 12 - 6;
      _seat = mesh.placeSeat;
    }
    _tx = _x;
    _tz = _z;
    _orbit = _face + 0.45;
    _publish();
    _ticker = createTicker(_onTick)..start();
    _load();
    _bootUnity();
  }

  Future<void> _bootUnity() async {
    if (kIsWeb || isFlutterTestEnvironment()) return;
    final player = unityPlayerPath();
    if (player == null) return;
    final room = UnityRoom(
      player: player,
      onFrame: (image) {
        if (!mounted) {
          image.dispose();
          return;
        }
        final first = _frame == null;
        setState(() {
          _frame?.dispose();
          _frame = image;
        });
        if (first) _keys.requestFocus();
      },
      onPlace: (x, z, seat) {
        if (!mounted) return;
        setState(() {
          _x = x;
          _z = z;
          _tx = x;
          _tz = z;
          _seat = seat;
        });
        _publish();
      },
      onLost: () {
        if (!mounted) return;
        setState(() {
          _frame?.dispose();
          _frame = null;
        });
      },
    );
    _unity = room;
    final ok = await room.start(
      mapId: widget.mapId,
      name: widget.user.username,
    );
    if (!mounted) {
      await room.stop();
      return;
    }
    if (!ok) {
      _unity = null;
      return;
    }
    _peerSig = _peerSignature();
    room.peers(widget.peers);
  }

  String _peerSignature() {
    return widget.peers
        .map((peer) =>
            '${peer.uid}:${peer.x.toStringAsFixed(3)}:${peer.y.toStringAsFixed(3)}:${peer.seat}:${peer.name}')
        .join('|');
  }

  Rect _letterbox(Size box, double width, double height) {
    final scale = math.min(box.width / width, box.height / height);
    final w = width * scale;
    final h = height * scale;
    return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
  }

  Future<void> _load() async {
    final files = <String>{
      'character',
      for (final prop in _props(widget.mapId)) prop.file,
    };
    final loaded = <String, SpaceMesh>{};
    for (final file in files) {
      try {
        loaded[file] = await SpaceMesh.load(file);
      } catch (error, stack) {
        debugPrint('Oda parçası okunamadı ($file): $error\n$stack');
      }
    }
    try {
      _rig = await CharacterRig.load();
    } catch (error, stack) {
      debugPrint('Karakter hareketi okunamadı: $error\n$stack');
    }
    if (!mounted) return;
    setState(() => _meshes.addAll(loaded));
  }

  @override
  void didUpdateWidget(VoiceSpaceScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mapId != widget.mapId) _unity?.map(widget.mapId);
    final sig = _peerSignature();
    if (sig != _peerSig) {
      _peerSig = sig;
      _unity?.peers(widget.peers);
    }
  }

  @override
  void dispose() {
    _unity?.stop();
    _frame?.dispose();
    _ticker.dispose();
    _keys.dispose();
    super.dispose();
  }

  (Vector3, Vector3) _cameraEnds() {
    final indoor = widget.mapId == 'library' || widget.mapId == 'raki';
    final distance = indoor ? 4.6 : 4.2;
    final height = indoor ? 1.95 : 2.15;
    return (
      Vector3(
        _x - math.sin(_orbit) * distance,
        height,
        _z - math.cos(_orbit) * distance,
      ),
      Vector3(_x, 1.25, _z),
    );
  }

  void _onTick(Duration elapsed) {
    final raw = (elapsed - _prev).inMicroseconds / 1000000.0;
    _prev = elapsed;
    if (raw <= 0) return;
    final dt = raw > 0.05 ? 0.05 : raw;
    _time += dt;
    if (_unity?.live == true) {
      final keys = HardwareKeyboard.instance.logicalKeysPressed;
      _unity!.syncKeys(
        forward: keys.contains(LogicalKeyboardKey.keyW) ||
            keys.contains(LogicalKeyboardKey.arrowUp),
        back: keys.contains(LogicalKeyboardKey.keyS) ||
            keys.contains(LogicalKeyboardKey.arrowDown),
        left: keys.contains(LogicalKeyboardKey.keyA) ||
            keys.contains(LogicalKeyboardKey.arrowLeft),
        right: keys.contains(LogicalKeyboardKey.keyD) ||
            keys.contains(LogicalKeyboardKey.arrowRight),
        q: keys.contains(LogicalKeyboardKey.keyQ),
        e: keys.contains(LogicalKeyboardKey.keyE),
      );
      return;
    }
    final mesh = VoiceMeshService.instance;
    if (mesh.takeAdmitted() && _seat < 0) {
      _tx = 0;
      _tz = 0;
    } else if (mesh.knocking && _seat < 0) {
      _tx = 0;
      _tz = (_zMax - 0.15).clamp(_zMin, _zMax);
    } else if (mesh.walkX != null && mesh.walkZ != null && _seat < 0) {
      final keys = HardwareKeyboard.instance.logicalKeysPressed;
      final steering = keys.contains(LogicalKeyboardKey.keyW) ||
          keys.contains(LogicalKeyboardKey.keyA) ||
          keys.contains(LogicalKeyboardKey.keyS) ||
          keys.contains(LogicalKeyboardKey.keyD);
      if (steering) {
        mesh.clearWalk();
      } else {
        _tx = mesh.walkX!.clamp(-_xLimit, _xLimit);
        _tz = mesh.walkZ!.clamp(_zMin, _zMax);
        final leftX = _tx - _x;
        final leftZ = _tz - _z;
        if (leftX * leftX + leftZ * leftZ < 0.36) mesh.clearWalk();
      }
    }
    final driven = _steer(dt);
    var stepping = false;
    if (!driven && _seat < 0) {
      final dx = _tx - _x;
      final dz = _tz - _z;
      final dist = math.sqrt(dx * dx + dz * dz);
      if (dist > 0.04) {
        stepping = true;
        final step = math.min(2.6 * dt, dist);
        _x += dx / dist * step;
        _z += dz / dist * step;
        _face = math.atan2(dx, dz);
        _publish();
      }
    }
    _gait = driven ? 2 : (stepping ? 1 : 0);
    if (mounted) setState(() {});
  }

  bool _steer(double dt) {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    if (keys.contains(LogicalKeyboardKey.keyQ)) _orbit -= 1.6 * dt;
    if (keys.contains(LogicalKeyboardKey.keyE)) _orbit += 1.6 * dt;
    var forward = 0.0;
    var strafe = 0.0;
    if (keys.contains(LogicalKeyboardKey.keyW) ||
        keys.contains(LogicalKeyboardKey.arrowUp)) {
      forward += 1;
    }
    if (keys.contains(LogicalKeyboardKey.keyS) ||
        keys.contains(LogicalKeyboardKey.arrowDown)) {
      forward -= 1;
    }
    if (keys.contains(LogicalKeyboardKey.keyD) ||
        keys.contains(LogicalKeyboardKey.arrowRight)) {
      strafe += 1;
    }
    if (keys.contains(LogicalKeyboardKey.keyA) ||
        keys.contains(LogicalKeyboardKey.arrowLeft)) {
      strafe -= 1;
    }
    if (forward == 0 && strafe == 0) return false;
    _seat = -1;
    final mx = math.sin(_orbit) * forward - math.cos(_orbit) * strafe;
    final mz = math.cos(_orbit) * forward + math.sin(_orbit) * strafe;
    final len = math.sqrt(mx * mx + mz * mz);
    if (len < 0.001) return false;
    final step = 3.6 * dt;
    _x = (_x + mx / len * step).clamp(-_xLimit, _xLimit);
    _z = (_z + mz / len * step).clamp(_zMin, _zMax);
    _tx = _x;
    _tz = _z;
    _face = math.atan2(mx, mz);
    _publish();
    return true;
  }

  void _publish() {
    final now = DateTime.now();
    if (_lastPublish != null &&
        now.difference(_lastPublish!) < const Duration(milliseconds: 180)) {
      return;
    }
    _lastPublish = now;
    VoiceMeshService.instance.updatePlace(
      x: ((_x + 6) / 12).clamp(0.08, 0.92),
      y: ((_z + 6) / 12).clamp(0.16, 0.94),
      seat: _seat,
    );
  }

  void _walkTo(double x, double z) {
    final seats = _seats(widget.mapId);
    var nearest = -1;
    var best = 0.9;
    for (var i = 0; i < seats.length; i++) {
      if (widget.peers.any((peer) => peer.seat == i)) continue;
      final d = math.sqrt(
          math.pow(x - seats[i].x, 2) + math.pow(z - seats[i].z, 2));
      if (d < best) {
        best = d;
        nearest = i;
      }
    }
    setState(() {
      if (nearest >= 0) {
        _seat = nearest;
        _x = seats[nearest].x;
        _z = seats[nearest].z;
        _face = _yawTo(widget.mapId, _x, _z);
        _tx = _x;
        _tz = _z;
      } else {
        _seat = -1;
        _tx = x.clamp(-_xLimit, _xLimit);
        _tz = z.clamp(_zMin, _zMax);
      }
    });
    _lastPublish = null;
    _publish();
  }

  void _tap(Offset local, Size size) {
    final nx = (local.dx / size.width) * 2 - 1;
    final ny = 1 - (local.dy / size.height) * 2;
    final (eye, focus) = _cameraEnds();
    final forward = (focus - eye).normalized();
    final right = forward.cross(Vector3(0, 1, 0)).normalized();
    final up = right.cross(forward).normalized();
    final dir = (forward + right * nx * 0.85 + up * ny * 0.55).normalized();
    if (dir.y > -0.05) return;
    final t = -eye.y / dir.y;
    if (t < 0 || t > 40) return;
    final hit = eye + dir * t;
    VoiceMeshService.instance.clearWalk();
    _walkTo(hit.x, hit.z);
  }

  CharacterInstance _actor(CharacterRig rig, int index, bool seated, int gait) {
    while (_cast.length <= index) {
      _cast.add(rig.spawn());
    }
    final clip = seated
        ? 'SitDown'
        : gait == 1
            ? 'Walk'
            : gait == 2
                ? 'Run'
                : 'Idle';
    final rate = clip == 'Walk' ? 1.8 : (clip == 'Run' ? 1.25 : 1.0);
    _cast[index].pose(
      clip: clip,
      time: seated ? 10 : _time * rate + index * 0.37,
      loop: !seated,
    );
    return _cast[index];
  }

  bool _groundFile(String file) =>
      file == 'kit_grass' ||
      file == 'kit_lawn' ||
      file == 'kit_sand' ||
      file == 'kit_sea';

  List<SpaceObject> _objects() {
    final objects = <SpaceObject>[];
    var bobIndex = 0;
    for (final prop in _props(widget.mapId)) {
      final mesh = _meshes[prop.file];
      if (mesh == null) continue;
      final wave = prop.bob
          ? math.sin(_time * (prop.file.contains('boat') ? 0.85 : 1.7) +
                  bobIndex * 1.3) *
              (prop.file.contains('boat') ? 0.045 : 0.06)
          : 0.0;
      if (prop.bob) bobIndex++;
      objects.add(SpaceObject(
        mesh: mesh,
        x: prop.x,
        y: prop.lift + wave,
        z: prop.z,
        yaw: prop.yaw,
        pitch: prop.pitch,
        layer: _groundFile(prop.file) ? 0 : 1,
      ));
    }
    final rig = _rig;
    final people = _meshes['character'];
    if (rig != null || people != null) {
      final crowd = <(double, double, bool, int, double)>[
        (
          _x,
          _z,
          _seat >= 0,
          _gait,
          _seat >= 0 ? _yawTo(widget.mapId, _x, _z) : _face,
        ),
      ];
      for (final peer in widget.peers.take(7)) {
        final px = peer.x * 12 - 6;
        final pz = peer.y * 12 - 6;
        final last = _peerAt[peer.uid];
        var moving = 0;
        var yaw = _yawTo(widget.mapId, px, pz);
        if (last != null) {
          final dx = px - last.$1;
          final dz = pz - last.$2;
          if (dx * dx + dz * dz > 0.0004) {
            moving = 2;
            yaw = math.atan2(dx, dz);
          }
        }
        _peerAt[peer.uid] = (px, pz);
        crowd.add((
          px,
          pz,
          peer.seat >= 0,
          peer.seat >= 0 ? 0 : moving,
          peer.seat >= 0 ? _yawTo(widget.mapId, px, pz) : yaw,
        ));
      }
      for (var i = 0; i < crowd.length; i++) {
        final (px, pz, seated, gait, yaw) = crowd[i];
        final mesh = rig == null ? people : _actor(rig, i, seated, gait).mesh;
        if (mesh == null) continue;
        objects.add(SpaceObject(
          mesh: mesh,
          x: px,
          y: widget.mapId == 'fish' ? 0.04 : 0,
          z: pz,
          yaw: yaw,
          scale: _personScale,
          plantFeet: rig == null,
          layer: 2,
        ));
      }
    }
    return objects;
  }

  (Color, Color, Color) _sky(String id) {
    switch (id) {
      case 'camp':
        return (
          const Color(0xFF241C40),
          const Color(0xFF6A558E),
          const Color(0xFFE7B48A),
        );
      case 'library':
        return (
          const Color(0xFF8C6848),
          const Color(0xFFC4A98A),
          const Color(0xFFE6D2BC),
        );
      case 'grill':
        return (
          const Color(0xFF8A4E32),
          const Color(0xFFD4895A),
          const Color(0xFFF0C49A),
        );
      case 'raki':
        return (
          const Color(0xFF1A2434),
          const Color(0xFF3E516C),
          const Color(0xFF8A6A58),
        );
      default:
        return (
          const Color(0xFF3E86C4),
          const Color(0xFF8EC4E4),
          const Color(0xFFE7F0D4),
        );
    }
  }

  List<(double, double)> _shadows() {
    final spots = <(double, double)>[(_x, _z)];
    for (final prop in _props(widget.mapId)) {
      if (prop.file.contains('pine') ||
          prop.file.contains('oak') ||
          prop.file.contains('palm')) {
        spots.add((prop.x, prop.z));
      }
    }
    return spots;
  }

  String _mood = 'sunset';

  List<SpaceCharacterTag> _characterTags() {
    final mesh = VoiceMeshService.instance;
    final tags = <SpaceCharacterTag>[];
    final myFresh = mesh.myEmoteAt != null &&
        DateTime.now().difference(mesh.myEmoteAt!).inSeconds < 8;
    tags.add(SpaceCharacterTag(
      name: widget.user.username.isNotEmpty ? widget.user.username : 'Sen',
      x: _x,
      y: _seat >= 0 ? 1.55 : 1.95,
      z: _z,
      speaking: mesh.isSpeaking(widget.user.uid),
      emote: myFresh ? (_emoteLabel[mesh.myEmote] ?? mesh.myEmote) : null,
    ));
    final seats = _seats(widget.mapId);
    for (final peer in widget.peers) {
      final px = (peer.seat >= 0 && peer.seat < seats.length)
          ? seats[peer.seat].x
          : (peer.x * 12 - 6);
      final pz = (peer.seat >= 0 && peer.seat < seats.length)
          ? seats[peer.seat].z
          : (peer.y * 12 - 6);
      final fresh = peer.emoteAt != null &&
          DateTime.now().difference(peer.emoteAt!).inSeconds < 8;
      tags.add(SpaceCharacterTag(
        name: peer.name,
        x: px,
        y: peer.seat >= 0 ? 1.55 : 1.95,
        z: pz,
        speaking: mesh.isSpeaking(peer.uid),
        emote: fresh ? (_emoteLabel[peer.emote] ?? peer.emote) : null,
      ));
    }
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final (eye, focus) = _cameraEnds();
    final sky = _sky(widget.mapId);
    final hearth = widget.mapId == 'camp' || widget.mapId == 'grill'
        ? (0.0, 0.45, 0.0)
        : null;
    final hasWater = widget.mapId == 'fish' || widget.mapId == 'raki';
    return Focus(
      focusNode: _keys,
      autofocus: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final frame = _frame;
          final fitted = frame == null
              ? null
              : _letterbox(
                  size, frame.width.toDouble(), frame.height.toDouble());
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              _keys.requestFocus();
              if (_unity?.live == true && fitted != null) {
                final local = details.localPosition;
                if (!fitted.contains(local)) return;
                _unity!.click(
                  (local.dx - fitted.left) / fitted.width,
                  1 - (local.dy - fitted.top) / fitted.height,
                );
                return;
              }
              _tap(details.localPosition, size);
            },
            onPanUpdate: (details) {
              if (_unity?.live == true) {
                _unity!.look(details.delta.dx * 0.005);
              } else {
                _orbit -= details.delta.dx * 0.005;
              }
            },
            child: Stack(
              children: [
                if (frame != null && fitted != null) ...[
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFF1A2430)),
                  ),
                  Positioned(
                    left: fitted.left,
                    top: fitted.top,
                    width: fitted.width,
                    height: fitted.height,
                    child: RawImage(image: frame, fit: BoxFit.fill),
                  ),
                ] else
                  Positioned.fill(
                    child: CustomPaint(
                      painter: SpacePainter(
                        objects: _objects(),
                        eye: eye,
                        focus: focus,
                        skyTop: sky.$1,
                        sky: sky.$2,
                        horizon: sky.$3,
                        shadows: _shadows(),
                        hearth: hearth,
                        time: _time,
                        mood: _mood,
                        hasWater: hasWater,
                        characterTags: _characterTags(),
                      ),
                    ),
                  ),
                Positioned(
                  left: 14,
                  top: 12,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _chip(voiceWorldTitle(widget.mapId)),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => setState(() {
                          _mood = switch (_mood) {
                            'sunset' => 'night',
                            'night' => 'day',
                            _ => 'sunset',
                          };
                        }),
                        child: _chip(switch (_mood) {
                          'night' => '🌙 Gece',
                          'day' => '☀️ Gündüz',
                          _ => '🌅 Gün Batımı',
                        }),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: _roomPeople(),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 64,
                  child: _roomCues(),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Text(
                    _seat < 0
                        ? 'Zemine dokunarak yürü · WASD basılı tut · sürükleyerek kamerayı çevir'
                        : 'Oturuyorsun · kalkmak için boş zemine dokun',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static const _emoteLabel = {
    'wave': 'el salladı',
    'laugh': 'gülüyor',
    'come': 'gel buraya',
    'clap': 'alkışladı',
    'bell': 'zil çaldı',
    'drum': 'davul çaldı',
  };

  Widget _roomPeople() {
    final mesh = VoiceMeshService.instance;
    final lines = <Widget>[];
    void addLine(String name, bool speaking, String emote, DateTime? at) {
      final fresh = at != null && DateTime.now().difference(at).inSeconds < 8;
      final cue = fresh ? _emoteLabel[emote] : null;
      lines.add(Text(
        speaking ? '$name · konuşuyor' : (cue != null ? '$name · $cue' : name),
        style: TextStyle(
          color: speaking ? const Color(0xFF86EFAC) : Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
        ),
      ));
    }

    addLine(
      widget.user.username.isNotEmpty ? widget.user.username : 'Sen',
      !widget.muted,
      mesh.myEmote,
      mesh.myEmoteAt,
    );
    for (final peer in widget.peers) {
      addLine(peer.name, !peer.muted, peer.emote, peer.emoteAt);
    }
    final knocks = widget.peers.where((p) => p.knock).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ...lines,
        for (final peer in knocks)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
              ),
              onPressed: () => VoiceMeshService.instance.setRoomCue(
                admitUid: peer.uid,
                emote: 'come',
              ),
              child: Text('${peer.name} kapıyı çaldı · içeri al'),
            ),
          ),
      ],
    );
  }

  Widget _roomCues() {
    return Wrap(
      spacing: 6,
      children: [
        _cueButton('El salla', () => VoiceMeshService.instance.setRoomCue(emote: 'wave')),
        _cueButton('Gül', () => VoiceMeshService.instance.setRoomCue(emote: 'laugh')),
        _cueButton('Gel', () => VoiceMeshService.instance.setRoomCue(emote: 'come')),
        _cueButton('Alkış', () => VoiceMeshService.instance.setRoomCue(emote: 'clap')),
        _cueButton('Zil', () => VoiceMeshService.instance.setRoomCue(emote: 'bell')),
        _cueButton('Davul', () => VoiceMeshService.instance.setRoomCue(emote: 'drum')),
        _cueButton(
          VoiceMeshService.instance.knocking ? 'Zili kapat' : 'Kapıyı çal',
          () => VoiceMeshService.instance
              .setRoomCue(knock: !VoiceMeshService.instance.knocking),
        ),
      ],
    );
  }

  Widget _cueButton(String label, VoidCallback onTap) {
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: onTap,
      child: Text(label),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}
