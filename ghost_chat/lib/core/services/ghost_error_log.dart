import 'package:flutter/foundation.dart';

import 'firestore_service.dart';

/// Uygulama hatalarının kısa halkası. Ayarlarda görünür, buluta da düşer.
class GhostErrorLog extends ChangeNotifier {
  GhostErrorLog._();
  static final GhostErrorLog instance = GhostErrorLog._();

  final List<String> _items = [];
  List<String> get items => List.unmodifiable(_items);

  void record(Object error) {
    final text = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return;
    final line = text.length > 280 ? text.substring(0, 280) : text;
    _items.insert(0, line);
    if (_items.length > 40) _items.removeLast();
    notifyListeners();
    debugPrint('GhostError: $line');
    FirestoreService.logClientError(line);
  }
}
