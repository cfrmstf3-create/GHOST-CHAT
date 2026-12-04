import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ghost_chat/core/l10n/app_l10n.dart';
import 'package:ghost_chat/core/services/crash_telemetry_service.dart';
import 'package:ghost_chat/core/widgets/ghost_logo.dart';
import 'package:ghost_chat/features/auth/presentation/pages/login_page.dart';
import 'package:ghost_chat/features/auth/presentation/pages/register_page.dart';
import 'package:ghost_chat/features/home/presentation/pages/kvkk_compliance_page.dart';
import 'package:ghost_chat/features/home/presentation/pages/search_view.dart';
import 'package:ghost_chat/features/home/presentation/pages/settings_view.dart';

Widget _wrapApp(Widget home) {
  return MaterialApp(
    builder: (context, child) => AppL10nScope(
      notifier: AppL10n.instance,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

void main() {
  group('v4.1.0 E2E UI Stability & Crash Telemetry', () {
    testWidgets('GhostLogo renders cleanly with zero missing-asset errors', (tester) async {
      await tester.pumpWidget(_wrapApp(const Scaffold(body: Center(child: GhostLogo(size: 64)))));
      await tester.pump();
      expect(find.byType(GhostLogo), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LoginPage, RegisterPage, SearchView, SettingsView and KvkkCompliancePage render without layout exceptions on desktop and mobile', (tester) async {
      final viewports = <Size>[
        const Size(1440, 900),
        const Size(390, 844),
      ];

      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        for (final page in <Widget>[
          const LoginPage(),
          const RegisterPage(),
          SearchView(onOpenChat: () {}),
          const SettingsView(),
          const KvkkCompliancePage(),
        ]) {
          await tester.pumpWidget(_wrapApp(page));
          await tester.pump(const Duration(milliseconds: 250));
          expect(
            tester.takeException(),
            isNull,
            reason: '${page.runtimeType} threw exception at $size',
          );
        }
      }

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    });

    test('CrashTelemetryService scrubs KVKK PII and parses Sentry DSN', () async {
      const raw =
          'Auth failed for ali.veli@example.com with Bearer secret_tok_999 and eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signature12345 tel +90 532 123 45 67';
      final scrubbed = CrashTelemetryService.scrubPii(raw);
      expect(scrubbed, isNot(contains('ali.veli@example.com')));
      expect(scrubbed, isNot(contains('secret_tok_999')));
      expect(scrubbed, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(scrubbed, contains('[EMAIL_REDACTED]'));
      expect(scrubbed, contains('Bearer [REDACTED]'));
      expect(scrubbed, contains('[JWT_REDACTED]'));

      final parsed = CrashTelemetryService.parseSentryDsn(
        'https://abc123key@o999.ingest.sentry.io/42',
      );
      expect(parsed, isNotNull);
      expect(parsed!.endpoint.toString(), 'https://o999.ingest.sentry.io/api/42/store/');
      expect(parsed.authHeader, contains('sentry_key=abc123key'));

      final sentUrls = <String>[];
      final svc = CrashTelemetryService.instance;
      svc.resetForTest();
      svc.enabled = true;
      svc.httpClientForTest = MockClient((req) async {
        sentUrls.add(req.url.toString());
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['message'].toString(), isNot(contains('ali.veli@example.com')));
        return http.Response('{"success":true}', 202);
      });

      await svc.captureError(
        StateError('Crash for ali.veli@example.com'),
        dsnOverride: 'https://abc123key@o999.ingest.sentry.io/42',
      );
      expect(sentUrls.length, 2);
      expect(sentUrls[0], contains('/api/42/store/'));
      expect(sentUrls[1], contains('/api/telemetry/error'));
      svc.resetForTest();
    });
  });
}
