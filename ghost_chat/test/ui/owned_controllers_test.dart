import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/widgets/owned_controllers.dart';

void main() {
  testWidgets(
      'diyalog kapanış animasyonu bitince controller serbest bırakılır, '
      'öncesinde metin okunabilir', (tester) async {
    late BuildContext rootContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) {
        rootContext = ctx;
        return const SizedBox.shrink();
      }),
    ));

    final ctrl = TextEditingController(text: 'merhaba');
    var disposed = false;
    ctrl.addListener(() {});
    String? readAfterPop;

    final future = showDialog<bool>(
      context: rootContext,
      builder: (ctx) => OwnedControllers(
        controllers: [ctrl],
        child: AlertDialog(
          content: TextField(controller: ctrl, autofocus: true),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tamam'),
            ),
          ],
        ),
      ),
    ).then((ok) {
      readAfterPop = ctrl.text;
      return ok;
    });
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'güncel metin');
    await tester.tap(find.text('Tamam'));
    await tester.pump(); // pop başladı, animasyon sürüyor
    expect(await future, isTrue);
    expect(readAfterPop, 'güncel metin');

    await tester.pumpAndSettle(); // animasyon bitti, rota kalktı
    expect(tester.takeException(), isNull);
    try {
      ctrl.addListener(() {});
    } on FlutterError {
      disposed = true;
    }
    expect(disposed, isTrue,
        reason: 'controller rota kalkınca dispose edilmeli');
  });
}
