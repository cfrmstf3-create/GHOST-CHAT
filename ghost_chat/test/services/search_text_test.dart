import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/message_search_filter.dart';
import 'package:ghost_chat/core/chat/search_text.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/gif_picker_service.dart';
import 'package:ghost_chat/core/services/mssql_api_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SearchText.fold', () {
    test('Türkçe büyük/küçük harf ve aksanları katlar', () {
      expect(SearchText.fold('İSTANBUL Işık'), 'istanbul isik');
      expect(SearchText.fold('ışık'), SearchText.fold('ISIK'));
      expect(SearchText.fold('Çağrı ÖZGÜR'), 'cagri ozgur');
      expect(SearchText.fold('Şeker Ğ'), 'seker g');
      expect(SearchText.fold('Café Ñandú Straße'), 'cafe nandu strasse');
    });

    test('birleşik işaretleri ve fazla boşlukları temizler', () {
      // "i" + U+0307 (birleşik nokta) → "i"
      expect(SearchText.fold('i̇stanbul'), 'istanbul');
      expect(SearchText.fold('  merhaba \t\n  dünya  '), 'merhaba dunya');
      expect(SearchText.fold('a​b'), 'ab');
      expect(SearchText.fold(null), '');
      expect(SearchText.fold(''), '');
    });
  });

  group('SearchText.tokens / matchesAll', () {
    test('baştaki @ ve # atılır, tekrarlar elenir', () {
      expect(SearchText.tokens('@Ali #oyun ali'), ['ali', 'oyun']);
      expect(SearchText.tokens('   '), isEmpty);
      expect(SearchText.tokens('@'), isEmpty);
      expect(SearchText.hasQuery('#'), isFalse);
      expect(SearchText.hasQuery('a'), isTrue);
      expect(SearchText.storedLowerPrefix('@Işık yılmaz'), 'işık');
      expect(SearchText.storedLowerPrefix('ali can'), 'ali');
      final tokens = SearchText.indexTokens(['Işık Yılmaz', '#oyun']);
      expect(tokens, contains('isik'));
      expect(tokens, contains('yilmaz'));
      expect(tokens, contains('oyun'));
      expect(tokens, contains('isi'));
    });

    test('her kelime alanlardan birinde geçmeli; sıra önemsiz', () {
      final fields = ['Ayşe Yılmaz', 'ayse_dev'];
      expect(SearchText.matches('yilmaz ayse', fields), isTrue);
      expect(SearchText.matches('AYŞE dev', fields), isTrue);
      expect(SearchText.matches('ayse kaya', fields), isFalse);
      expect(SearchText.matches('', fields), isTrue);
      expect(SearchText.matches('x', const [null, '']), isFalse);
    });
  });

  group('SearchText.score', () {
    test('tam ve baştan eşleşme içerir eşleşmesinden önce gelir', () {
      final t = SearchText.tokens('ali');
      final exact = SearchText.score(t, primary: ['ali']);
      final prefix = SearchText.score(t, primary: ['alican']);
      final wordStart = SearchText.score(t, primary: ['veli_ali_x']);
      final contains = SearchText.score(t, primary: ['kalibre']);
      expect(exact, greaterThan(prefix));
      expect(prefix, greaterThan(wordStart));
      expect(wordStart, greaterThan(contains));
      expect(contains, greaterThan(0));
      expect(SearchText.score(const [], primary: ['ali']), 0);
    });

    test('birincil alan ikincilden ağır basar', () {
      final t = SearchText.tokens('deniz');
      expect(
        SearchText.score(t, primary: ['deniz']),
        greaterThan(SearchText.score(t, secondary: ['deniz'])),
      );
    });
  });

  group('FirestoreService.userMatchesSearch', () {
    final user = <String, dynamic>{
      'username': 'isik_dev',
      'fullName': 'Işık Çelik',
      'email': 'isik.celik@example.com',
    };

    test('kullanıcı adı, ad soyad ve e-posta yerel kısmı eşleşir', () {
      expect(FirestoreService.userMatchesSearch(user, 'IŞIK'), isTrue);
      expect(FirestoreService.userMatchesSearch(user, 'celik isik'), isTrue);
      expect(FirestoreService.userMatchesSearch(user, '@isik_dev'), isTrue);
      expect(FirestoreService.userMatchesSearch(user, 'isik.celik'), isTrue);
      expect(FirestoreService.userMatchesSearch(user, 'ahmet'), isFalse);
      expect(FirestoreService.userMatchesSearch(user, ''), isFalse);
    });

    test('alan adı tek başına herkesi listelemez; tam e-posta eşleşir', () {
      expect(FirestoreService.userMatchesSearch(user, 'example'), isFalse);
      expect(
        FirestoreService.userMatchesSearch(user, 'isik.celik@example.com'),
        isTrue,
      );
    });
  });

  group('MessageSearchFilter', () {
    test('from: görünen adla da eşleşir ve Türkçe katlanır', () {
      final q = MessageSearchFilter.parse('from:ışık selam');
      expect(
        MessageSearchFilter.matches(
          query: q,
          senderUsername: 'dev42',
          senderDisplayName: 'Işık Çelik',
          text: 'SELAM millet',
          timestamp: DateTime(2026, 12, 1),
        ),
        isTrue,
      );
      expect(q.isEmpty, isFalse);
      expect(MessageSearchFilter.parse('   ').isEmpty, isTrue);
    });

    test('Türkçe filtre takma adları çalışır', () {
      expect(MessageSearchFilter.parse('has:resim').hasImage, isTrue);
      expect(MessageSearchFilter.parse('has:baglanti').hasLink, isTrue);
      expect(MessageSearchFilter.parse('has:dosya').hasFile, isTrue);
    });
  });

  group('Modeller', () {
    test('GhostServer.fromJson gevşek tipleri güvenle okur', () {
      final s = GhostServer.fromJson({
        '_docId': 'srv_1',
        'name': 'Oyun Kulübü',
        'createdAt': DateTime(2026, 11, 2),
        'memberCount': '12',
        'onlineCount': null,
        'tags': ['oyun', 'fps'],
      });
      expect(s.id, 'srv_1');
      expect(s.name, 'Oyun Kulübü');
      expect(s.createdAt, DateTime(2026, 11, 2));
      expect(s.memberCount, 12);
      expect(s.onlineCount, 1); // alan yoksa varsayılan 1 (sahibi)
      expect(s.tags, ['oyun', 'fps']);

      final t = GhostServer.fromJson({
        'id': 'srv_2',
        'name': 'X',
        'createdAt': 1764633600000,
        'memberCount': 0,
        'tags': 'oyun',
      });
      expect(t.memberCount, 1);
      expect(t.tags, isEmpty);
      // 1764633600000 ms = 2 Aralık 2025 (epoch ms olarak okunur)
      expect(t.createdAt.toUtc().year, 2025);
      expect(t.createdAt.toUtc().month, 12);
    });
  });

  group('AppDataService.dedupeUsers', () {
    GhostUserModel u(String uid, String email) => GhostUserModel(
        uid: uid, username: 'cafer_ekizoglu', fullName: 'C', email: email);

    test('aynı e-postalı eski google_ kaydı gerçek hesaba indirgenir', () {
      final out = AppDataService.dedupeUsers([
        u('google_123', 'Cafer@Example.com'),
        u('realUid', 'cafer@example.com'),
        u('other', 'x@example.com'),
        u('a1', 'a1@ghostchat.im'),
        u('a2', 'a2@ghostchat.im'),
        u('meOld', 'me@example.com'),
      ], excludeEmail: 'ME@example.com');
      expect(out.map((e) => e.uid), ['realUid', 'other', 'a1', 'a2']);
    });
  });

  group('GIF kataloğu', () {
    test('yerleşik GIF araması Türkçe karakter duyarsızdır', () {
      final res = GifPickerService.searchBuiltIn('alkis');
      expect(res.map((g) => g.title), contains('Alkış / Bravo'));
      expect(GifPickerService.searchBuiltIn('').length,
          GifPickerService.builtInGifs.length);
      expect(GifPickerService.searchBuiltIn('zzzyyy'), isEmpty);
    });
  });

  group('MssqlApiService devre kesici', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      MssqlApiService.resetForTesting();
    });
    tearDown(MssqlApiService.resetForTesting);

    test('HTML 404 (eski backend, rota yok) MSSQL çağrılarını durdurur',
        () async {
      MssqlApiService.backendUrlOverrideForTesting = 'https://api.example.com';
      MssqlApiService.authTokenResolverForTesting = () async => 'jwt';
      var calls = 0;
      MssqlApiService.httpClientOverrideForTesting = MockClient((_) async {
        calls++;
        return http.Response(
          '<!DOCTYPE html><html><body>Cannot GET /api/db/search</body></html>',
          404,
          headers: {'content-type': 'text/html'},
        );
      });

      final res = await MssqlApiService.searchAll('ali');
      expect(res.users, isEmpty);
      expect(MssqlApiService.isTemporarilyUnavailable, isTrue);
      expect(calls, 1);
    });

    test('JSON 404 (doküman yok) devreyi açmaz', () async {
      MssqlApiService.backendUrlOverrideForTesting = 'https://api.example.com';
      MssqlApiService.authTokenResolverForTesting = () async => 'jwt';
      MssqlApiService.httpClientOverrideForTesting = MockClient(
        (_) async => http.Response('{"success":false,"error":"yok"}', 404),
      );

      final res = await MssqlApiService.getDoc('users', 'nobody');
      expect(res, isNull);
      expect(MssqlApiService.isTemporarilyUnavailable, isFalse);
    });
  });
}
