import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('About shows the version and the networks', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'Coche de Línea',
      packageName: 'cochelinea',
      version: '1.2.3',
      buildNumber: '4',
      buildSignature: '',
    );
    lang.value = 'es';
    await tester.binding.setSurfaceSize(const Size(360, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Versión 1.2.3'), findsOneWidget);
    expect(find.text('Transporte interurbano y metropolitano de Castilla y León'), findsOneWidget);
    expect(find.textContaining('Palencia, Ávila, Soria y Segovia'), findsOneWidget);
    expect(find.textContaining('GPL-3.0, sin ninguna garantía'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
