import 'dart:convert';

import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/update_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _mobile = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

void main() {
  void setUpApp({String? installer}) {
    lang.value = 'es';
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: '',
      packageName: '',
      version: '1.1.1',
      buildNumber: '3',
      buildSignature: '',
      installerStore: installer,
    );
  }

  Future<void> check(WidgetTester tester, {int status = 200}) async {
    final body = jsonEncode({
      'tag_name': 'v1.2.0',
      'html_url': 'https://example.com',
      'assets': [
        {'name': 'cochelinea-1.2.0.ipa'},
        {'name': 'cochelinea-1.2.0.apk'},
      ],
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    http.runWithClient(
      () => checkForUpdate(tester.element(find.byType(Scaffold))),
      () => MockClient((_) async => http.Response(body, status)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('notifies once per version', (tester) async {
    setUpApp();
    await check(tester);
    expect(find.text('Nueva versión disponible'), findsOneWidget);
    expect(find.text('Coche de Línea 1.2.0'), findsOneWidget);
    expect(find.text('Actualizar'), findsOneWidget);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    await check(tester);
    expect(find.text('Nueva versión disponible'), findsNothing);
  }, variant: _mobile);

  testWidgets('a failed check is silent and tried again', (tester) async {
    setUpApp();
    await check(tester, status: 403);
    expect(find.text('Nueva versión disponible'), findsNothing);
    await check(tester);
    expect(find.text('Nueva versión disponible'), findsOneWidget);
  }, variant: _mobile);

  testWidgets('leaves Play installs to Play', (tester) async {
    setUpApp(installer: 'com.android.vending');
    await check(tester);
    expect(find.text('Nueva versión disponible'), findsNothing);
  });
}
