import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../../core/services/voice_mesh_service.dart';

bool isFlutterTestEnvironment() =>
    const bool.fromEnvironment('FLUTTER_TEST') ||
    Platform.environment['FLUTTER_TEST'] == 'true';

String? unityPlayerPath() {
  final env = Platform.environment['GHOST_UNITY_PLAYER'];
  if (env != null && env.isNotEmpty && _playerReady(env)) return env;
  final sep = Platform.pathSeparator;
  final names = Platform.isWindows
      ? const ['GhostRoom.exe']
      : const ['GhostRoom.x86_64', 'GhostRoom'];
  final folder = Platform.isWindows ? 'windows' : 'linux';
  var dir = Directory(File(Platform.resolvedExecutable).parent.path);
  for (var hop = 0; hop < 8; hop++) {
    final bases = [
      [dir.path, 'unity', 'build', folder].join(sep),
      [dir.path, 'build', folder].join(sep),
      dir.path,
    ];
    for (final base in bases) {
      for (final name in names) {
        final full = [base, name].join(sep);
        if (_playerReady(full)) return full;
      }
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

bool _playerReady(String player) {
  final file = File(player);
  if (!file.existsSync()) return false;
  final sep = Platform.pathSeparator;
  final slash = player.lastIndexOf(sep);
  final dir = slash < 0 ? '.' : player.substring(0, slash);
  var stem = slash < 0 ? player : player.substring(slash + 1);
  if (stem.endsWith('.exe')) stem = stem.substring(0, stem.length - 4);
  if (stem.endsWith('.x86_64')) stem = stem.substring(0, stem.length - 7);
  return Directory('$dir$sep${stem}_Data').existsSync();
}

class UnityRoom {
  UnityRoom({
    required this.player,
    required this.onFrame,
    required this.onPlace,
    required this.onLost,
  });

  final String player;
  final void Function(ui.Image image) onFrame;
  final void Function(double x, double z, int seat) onPlace;
  final void Function() onLost;

  bool live = false;
  bool _closed = false;
  Process? _proc;
  Socket? _socket;
  ServerSocket? _server;
  final _raw = BytesBuilder(copy: false);
  Uint8List? _pendingJpeg;
  bool _decoding = false;
  int _keys = -1;
  DateTime? _keysAt;
  String _map = 'fish';

  Future<bool> start({required String mapId, required String name}) async {
    _map = mapId;
    ServerSocket? server;
    Process? proc;
    try {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      final sep = Platform.pathSeparator;
      final slash = player.lastIndexOf(sep);
      final work = slash < 0 ? '.' : player.substring(0, slash);
      proc = await Process.start(
        player,
        [
          '-screen-fullscreen',
          '0',
          '-screen-width',
          '64',
          '-screen-height',
          '64',
          '-popupwindow',
          '-ghost-port',
          '${server.port}',
        ],
        workingDirectory: work,
        mode: ProcessStartMode.normal,
      );
      _proc = proc;
      unawaited(proc.stdout.drain<void>());
      unawaited(proc.stderr.drain<void>());
      unawaited(proc.exitCode.then((_) {
        live = false;
        if (!_closed) onLost();
      }));
      final socket = await server.first.timeout(const Duration(seconds: 75));
      if (_closed) {
        socket.destroy();
        proc.kill();
        return false;
      }
      _socket = socket;
      live = true;
      socket.listen(_onBytes, onError: (_) => _drop(), onDone: _drop);
      _send({
        'op': 'hello',
        'map': _map,
        'name': name,
      });
      return true;
    } catch (error) {
      live = false;
      proc?.kill();
      debugNote('Unity odası açılmadı: $error');
      return false;
    } finally {
      try {
        await server?.close();
      } catch (_) {}
    }
  }

  void map(String id) {
    _map = id;
    if (live) _send({'op': 'map', 'map': id, 'name': ''});
  }

  void syncKeys({
    required bool forward,
    required bool back,
    required bool left,
    required bool right,
    required bool q,
    required bool e,
  }) {
    if (!live) return;
    final mask = (forward ? 1 : 0) |
        (back ? 2 : 0) |
        (left ? 4 : 0) |
        (right ? 8 : 0) |
        (q ? 16 : 0) |
        (e ? 32 : 0);
    final now = DateTime.now();
    if (mask == _keys &&
        _keysAt != null &&
        now.difference(_keysAt!) < const Duration(milliseconds: 90)) {
      return;
    }
    _keys = mask;
    _keysAt = now;
    _send({
      'op': 'keys',
      'f': forward ? 1 : 0,
      'b': back ? 1 : 0,
      'l': left ? 1 : 0,
      'r': right ? 1 : 0,
      'q': q ? 1 : 0,
      'e': e ? 1 : 0,
    });
  }

  void look(double dx) {
    if (!live) return;
    _send({'op': 'look', 'dx': dx});
  }

  void zoom(double delta) {
    if (!live) return;
    _send({'op': 'zoom', 'dy': delta});
  }

  void click(double u, double v) {
    if (!live) return;
    _send({'op': 'click', 'u': u, 'v': v});
  }

  void peers(List<VoicePeerState> people) {
    if (!live) return;
    _send(buildPeersMessage(people));
  }

  static Map<String, Object?> buildPeersMessage(List<VoicePeerState> people) {
    return {
      'op': 'peers',
      'list': [
        for (final peer in people.take(8))
          {
            'uid': peer.uid,
            'name': peer.name,
            'x': peer.x,
            'y': peer.y,
            'seat': peer.seat,
          },
      ],
    };
  }

  static ({double x, double z, int seat})? parsePlaceMessage(String text) {
    try {
      final msg = jsonDecode(text);
      if (msg is! Map || msg['op'] != 'place') return null;
      final x = msg['x'];
      final z = msg['z'];
      final seat = msg['seat'];
      if (x is! num || z is! num || seat is! num) return null;
      return (x: x.toDouble(), z: z.toDouble(), seat: seat.toInt());
    } catch (_) {
      return null;
    }
  }

  Future<void> stop() async {
    if (_closed) return;
    _closed = true;
    live = false;
    _send({'op': 'bye'});
    try {
      await _socket?.close();
    } catch (_) {}
    _proc?.kill();
    try {
      await _server?.close();
    } catch (_) {}
  }

  void _send(Map<String, Object?> message) {
    final socket = _socket;
    if (socket == null || _closed) return;
    final List<int> body;
    try {
      body = utf8.encode(jsonEncode(message));
    } catch (_) {
      return;
    }
    final head = ByteData(8);
    head.setUint32(0, 1);
    head.setUint32(4, body.length);
    try {
      socket.add(head.buffer.asUint8List());
      socket.add(body);
    } catch (_) {
      _drop();
    }
  }

  void _onBytes(List<int> data) {
    _raw.add(data);
    final bytes = _raw.toBytes();
    var offset = 0;
    while (bytes.length - offset >= 8) {
      final view = ByteData.sublistView(bytes, offset, offset + 8);
      final type = view.getUint32(0);
      final len = view.getUint32(4);
      if (len > 8 * 1024 * 1024) {
        _drop();
        return;
      }
      if (bytes.length - offset < 8 + len) break;
      final payload = Uint8List.fromList(
        Uint8List.sublistView(bytes, offset + 8, offset + 8 + len),
      );
      offset += 8 + len;
      if (type == 1) {
        _onJson(utf8.decode(payload, allowMalformed: true));
      } else if (type == 2) {
        _pendingJpeg = payload;
        if (!_decoding) unawaited(_pump());
      }
    }
    if (offset == 0) return;
    final rest = offset == bytes.length
        ? Uint8List(0)
        : Uint8List.fromList(Uint8List.sublistView(bytes, offset));
    _raw.clear();
    if (rest.isNotEmpty) _raw.add(rest);
  }

  void _onJson(String text) {
    final place = parsePlaceMessage(text);
    if (place == null) return;
    onPlace(place.x, place.z, place.seat);
  }

  Future<void> _pump() async {
    _decoding = true;
    while (_pendingJpeg != null && !_closed) {
      final jpg = _pendingJpeg!;
      _pendingJpeg = null;
      try {
        final codec = await ui.instantiateImageCodec(jpg);
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (_closed) {
          frame.image.dispose();
          break;
        }
        onFrame(frame.image);
      } catch (_) {}
    }
    _decoding = false;
  }

  void _drop() {
    live = false;
    if (!_closed) onLost();
  }
}

void debugNote(String message) {
  stderr.writeln(message);
}
