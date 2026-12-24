import 'dart:convert';

import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/map_style.dart';
import 'package:cochelinea/settings_screen.dart';
import 'package:cochelinea/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    themeMode.value = ThemeMode.system;
  });

  test('follows the system unless a valid choice was saved', () async {
    await loadThemeMode();
    expect(themeMode.value, ThemeMode.system);
    SharedPreferences.setMockInitialValues({'theme': 'sepia'});
    await loadThemeMode();
    expect(themeMode.value, ThemeMode.system);
  });

  test('the choice is saved and restored', () async {
    await setThemeMode(ThemeMode.dark);
    themeMode.value = ThemeMode.system;
    await loadThemeMode();
    expect(themeMode.value, ThemeMode.dark);
  });

  test('only dark colors on dark backgrounds are lightened', () {
    expect(visibleColor(accent, Brightness.light), accent);
    expect(visibleColor(Colors.white, Brightness.dark), Colors.white);
    for (final c in [accent, Colors.black]) {
      expect(visibleColor(c, Brightness.dark).computeLuminance(), greaterThanOrEqualTo(0.18));
    }
  });

  test('the dark map gets lighter streets and keeps the rest of each layer', () {
    final out = jsonDecode(
      recolorDark(
        '{"layers":[{"id":"highway_minor","type":"line","paint":{"line-color":"#181818","line-width":2}},'
        '{"id":"unknown","type":"line"}]}',
      ),
    );
    expect(out['layers'][0]['paint'], {'line-color': '#555a66', 'line-width': 2});
    expect(out['layers'][1], {'id': 'unknown', 'type': 'line'});
  });

  testWidgets('choosing dark in settings changes the theme', (tester) async {
    lang.value = 'en';
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (_, mode, _) => MaterialApp(
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(Brightness.dark),
          themeMode: mode,
          home: const SettingsScreen(),
        ),
      ),
    );
    Brightness brightness() => Theme.brightnessOf(tester.element(find.byType(ListView)));
    expect(brightness(), Brightness.light);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
  });
}
