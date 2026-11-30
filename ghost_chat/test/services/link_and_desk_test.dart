import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/link_preview.dart';
import 'package:ghost_chat/core/security/input_sanitizer.dart';
import 'package:ghost_chat/core/services/community_rules.dart';

void main() {
  test('bağlantı önizlemesi özel ağları ve başlığı ayırır', () {
    expect(LinkPreviewParser.firstUrl('bak https://ornek.com/a'), 'https://ornek.com/a');
    expect(LinkPreviewParser.firstUrl('http://ornek.com'), isNull);
    expect(LinkPreviewParser.firstUrl('https://127.0.0.1/gizli'), isNull);
    expect(LinkPreviewParser.firstUrl('https://192.168.1.4/a'), isNull);
    final preview = LinkPreviewParser.fromHtml(
      'https://ornek.com',
      '<meta property="og:title" content="Merhaba &amp; selam"><meta property="og:description" content="kisa">',
    );
    expect(preview?.title, 'Merhaba & selam');
    expect(preview?.description, 'kisa');
  });

  test('daha yeni defter durur, güvenli kelime süzülür', () {
    final older = {'savedAt': '2026-01-01T00:00:00.000', 'notes': 'eski'};
    final newer = {'savedAt': '2026-06-01T00:00:00.000', 'notes': 'yeni'};
    expect(DeskSync.preferNewer(older, newer)['notes'], 'yeni');
    expect(DeskSync.preferNewer(newer, older)['notes'], 'yeni');
    expect(DeskSync.safeWords(['Spam!', 'ok', 'a', 'tamam123']), ['ok', 'tamam123']);
  });

  test('arşiv başlığı ve çalıştırılabilir uzantı', () {
    expect(FileSecurity.archiveHeaderOk('zip', [0x50, 0x4B, 0x03, 0x04]), isTrue);
    expect(FileSecurity.archiveHeaderOk('zip', [0x00, 0x00, 0x00, 0x00]), isFalse);
    expect(FileSecurity.isDangerous('kurulum.exe'), isTrue);
    expect(FileSecurity.allowedDocumentExtensions.contains('zip'), isTrue);
    expect(FileSecurity.allowedDocumentExtensions.contains('pdf'), isTrue);
  });
}
