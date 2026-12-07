import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/input_sanitizer.dart';
import 'package:ghost_chat/core/security/server_admin_policy.dart';

void main() {
  test('rol adı tehlikeli karakterleri atar', () {
    expect(ServerAdminPolicy.cleanName('  Mod\u202eeratör  '), 'Moderatör');
    expect(ServerAdminPolicy.cleanName('<script>'), 'script');
    expect(ServerAdminPolicy.cleanName('a'), isNull);
    expect(ServerAdminPolicy.isOwner('u1', 'u1'), isTrue);
    expect(ServerAdminPolicy.isOwner('u1', 'u2'), isFalse);
  });

  test('sahte uzantılı dosya görsel sayılmaz', () {
    expect(FileSecurity.detectImageMime(Uint8List.fromList([0x4D, 0x5A])), isNull);
    expect(
      FileSecurity.detectImageMime(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])),
      'image/jpeg',
    );
  });
}
