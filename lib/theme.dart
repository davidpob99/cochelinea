import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const accent = Color(0xFF4B0D1A); // CyL maroon

final themeMode = ValueNotifier(ThemeMode.system);

Future<void> loadThemeMode() async {
  final saved = (await SharedPreferences.getInstance()).getString('theme');
  themeMode.value = ThemeMode.values.asNameMap()[saved] ?? ThemeMode.system;
}

Future<void> setThemeMode(ThemeMode mode) async {
  themeMode.value = mode;
  await (await SharedPreferences.getInstance()).setString('theme', mode.name);
}

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final divider = dark ? const Color(0xFF3A3B41) : const Color(0xFFE2E3E8);
  final surface = dark ? const Color(0xFF1E1E22) : Colors.white;
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      primary: dark ? null : accent, // The maroon is unreadable on dark surfaces.
      surface: surface,
      // Menus and date picker; the seed would tint them brown in dark mode.
      surfaceContainer: dark ? const Color(0xFF26262B) : null,
      surfaceContainerHigh: dark ? const Color(0xFF26262B) : null,
      surfaceContainerHighest: dark ? const Color(0xFF33343A) : const Color(0xFFE4E5EA),
      outlineVariant: divider,
    ),
    scaffoldBackgroundColor: dark ? const Color(0xFF121214) : const Color(0xFFF2F3F7),
    dividerColor: divider,
    appBarTheme: AppBarThemeData(backgroundColor: surface, surfaceTintColor: surface),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface),
    dialogTheme: DialogThemeData(backgroundColor: surface),
  );
}

/// [color], lightened in dark mode if it would get lost on a dark background.
Color visibleColor(Color color, Brightness brightness) {
  if (brightness == Brightness.light || color.computeLuminance() >= 0.18) return color;
  var hsl = HSLColor.fromColor(color);
  while (hsl.toColor().computeLuminance() < 0.18) {
    hsl = hsl.withLightness((hsl.lightness + 0.02).clamp(0, 1));
  }
  return hsl.toColor();
}

extension ThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  Color visible(Color color) => visibleColor(color, Theme.brightnessOf(this));
}
