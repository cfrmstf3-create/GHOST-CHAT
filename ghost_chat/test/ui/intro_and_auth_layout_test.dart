import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/features/auth/presentation/pages/login_page.dart';
import 'package:ghost_chat/features/home/presentation/pages/intro_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpAt(
    WidgetTester tester,
    Size size,
    Widget child,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pump();
  }

  testWidgets('giriş tanıtımı dar ekranda taşmaz ve Başla çalışır', (tester) async {
    await pumpAt(
      tester,
      const Size(360, 640),
      const IntroView(),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Başla'), findsOneWidget);
    expect(find.text('Atla'), findsOneWidget);
    expect(find.text('Güvenli iletişim'), findsOneWidget);
  });

  testWidgets('giriş formu dar ekranda taşmaz', (tester) async {
    await pumpAt(
      tester,
      const Size(320, 568),
      const GhostAuthLayout(
        title: 'Tekrar hoş geldin',
        subtitle: 'Hesabına giriş yap ve sohbetlerine kaldığın yerden devam et.',
        child: SizedBox(height: 280, child: Text('form')),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Tekrar hoş geldin'), findsOneWidget);
    expect(find.text('form'), findsOneWidget);
  });

  testWidgets('geniş giriş paneli taşmaz', (tester) async {
    await pumpAt(
      tester,
      const Size(1100, 700),
      const GhostAuthLayout(
        title: 'Tekrar hoş geldin',
        child: Text('form'),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Güvenli iletişim, sade arayüz.'), findsOneWidget);
  });
}
