import 'dart:io';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final countries = [
    'tr', 'us', 'gb', 'de', 'fr', 'es', 'it', 'ru', 'cn', 'jp',
    'kr', 'sa', 'ae', 'eg', 'iq', 'ir', 'pk', 'bd', 'in', 'id',
    'ph', 'th', 'vn', 'my', 'sg', 'au', 'nz', 'br', 'mx', 'ar',
    'cl', 'co', 'pe', 'ca', 'nl', 'be', 'ch', 'at', 'se', 'no',
    'dk', 'fi', 'pl', 'ua', 'cz', 'gr', 'pt', 'za', 'ng', 'ke', 'ma'
  ];
  // il (Israel) explicitly excluded

  final outDir = Directory('assets/images/flags');
  await outDir.create(recursive: true);

  final client = http.Client();
  try {
    for (final code in countries) {
      final url = 'https://flagcdn.com/w160/$code.png';
      try {
        final response = await client.get(Uri.parse(url));
        if (response.statusCode == 200) {
          final file = File('assets/images/flags/$code.png');
          await file.writeAsBytes(response.bodyBytes);
          print('OK $code.png (${response.bodyBytes.length} bytes)');
        } else {
          print('SKIP $code - HTTP ${response.statusCode}');
        }
      } catch (e) {
        print('FAIL $code - $e');
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }
  } finally {
    client.close();
  }
  print('Done. Flags written to assets/images/flags/');
}
