import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/music_search_service.dart';

void main() {
  test('Deezer ve iTunes sonuçları birleşir, önizlemesiz parça da kalır', () {
    final deezer = MusicSearchService.tracksFromDeezer({
      'data': [
        {
          'id': 1,
          'title': 'Şımarık',
          'preview': 'https://cdns.example/preview.mp3',
          'artist': {'name': 'Tarkan'},
          'album': {'cover_xl': 'https://cdn.example/art.jpg'},
        },
        {
          'id': 2,
          'title': 'Sessiz',
          'preview': '',
          'artist': {'name': 'Yeni'},
          'album': {'cover_medium': 'http://cdn.example/small.jpg'},
        },
      ],
    });
    final itunes = MusicSearchService.tracksFromItunes({
      'results': [
        {
          'trackId': 9,
          'trackName': 'Şımarık',
          'artistName': 'Tarkan',
          'previewUrl': '',
          'artworkUrl100': 'https://is1.mzstatic.com/100x100bb.jpg',
        },
        {
          'trackId': 10,
          'trackName': 'Blinding Lights',
          'artistName': 'The Weeknd',
          'previewUrl': 'http://audio.example/preview.m4a',
          'artworkUrl100': 'https://is1.mzstatic.com/100x100bb.jpg',
        },
      ],
    });

    expect(deezer, hasLength(2));
    expect(deezer.last.hasPreview, isFalse);
    expect(deezer.last.openUrl, contains('open.spotify.com/search/'));
    expect(deezer.last.artworkUrl, startsWith('https://'));

    final merged = MusicSearchService.mergeTracks([deezer, itunes]);
    expect(merged.map((m) => m.title), containsAll(['Şımarık', 'Sessiz', 'Blinding Lights']));
    final simarik = merged.firstWhere((m) => m.title == 'Şımarık');
    expect(simarik.hasPreview, isTrue);
    expect(merged.firstWhere((m) => m.title == 'Blinding Lights').previewUrl,
        startsWith('https://'));
  });

  test('kayıtlı müzik önizlemesiz de okunur ve Spotify adresi üretir', () {
    final music = StoryMusic.fromMap({
      'title': 'Geri Dön',
      'artist': 'Sezen Aksu',
      'previewUrl': '',
    });
    expect(music, isNotNull);
    expect(music!.hasPreview, isFalse);
    expect(music.openUrl, contains('Sezen%20Aksu'));
  });
}
