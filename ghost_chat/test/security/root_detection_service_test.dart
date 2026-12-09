import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/root_detection_service.dart';

void main() {
  group('Android root property heuristics', () {
    test('finds test-keys in standard and comma-separated build tags', () {
      expect(
        RootDetectionService.androidPropertiesIndicateRoot({
          'ro.build.tags': 'release-keys test-keys',
        }),
        isTrue,
      );
      expect(
        RootDetectionService.androidPropertiesIndicateRoot({
          'ro.build.tags': 'release-keys,test-keys',
        }),
        isTrue,
      );
    });

    test('does not flag production tags or unrelated properties', () {
      expect(
        RootDetectionService.androidPropertiesIndicateRoot({
          'ro.build.tags': 'release-keys',
          'ro.debuggable': '1',
        }),
        isFalse,
      );
      expect(RootDetectionService.androidPropertiesIndicateRoot({}), isFalse);
    });
  });
}
