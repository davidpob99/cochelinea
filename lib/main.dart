import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'alerts_screen.dart';
import 'api.dart';
import 'card_screen.dart';
import 'favorites.dart';
import 'favorites_screen.dart';
import 'i18n.dart';
import 'lines_screen.dart';
import 'map_screen.dart';
import 'native_tab_bar.dart';
import 'planner/saved_places.dart';
import 'update_check.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Favorites.instance.load();
  PlannerPrefs.instance.load();
  Api.preload();
  await loadLang();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Coche de Línea',
    locale: Locale(lang.value),
    supportedLocales: const [Locale('es'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        primary: accent,
        surface: Colors.white,
        outlineVariant: const Color(0xFFE2E3E8),
      ),
      scaffoldBackgroundColor: bg,
      dividerColor: const Color(0xFFE2E3E8),
    ),
    home: const Shell(),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  static const _tabs = [
    (Icons.map_outlined, 'map', 'Map'),
    (Icons.departure_board_outlined, 'clock', 'Real time'),
    (Icons.route_outlined, 'point.topleft.down.to.point.bottomright.curvepath', 'Lines'),
    (Icons.qr_code_2, 'qrcode', 'Card'),
    (Icons.warning_amber_rounded, 'exclamationmark.triangle', 'Alerts'),
  ];
  static final _native = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => checkForUpdate(context));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBody: true,
    body: IndexedStack(
      index: _tab,
      children: const [MapScreen(), FavoritesScreen(), LinesScreen(), CardScreen(), AlertsScreen()],
    ),
    bottomNavigationBar: _native
        ? NativeTabBar(
            items: [for (final (_, symbol, label) in _tabs) (t(label), symbol)],
            selected: _tab,
            onTap: (i) => setState(() => _tab = i),
          )
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: MapOverlay(
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Colors.black12),
                    boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 12)],
                  ),
                  child: Row(
                    children: [
                      for (final (i, (icon, _, label)) in _tabs.indexed)
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _tab = i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: i == _tab ? Colors.black.withValues(alpha: 0.07) : null,
                                borderRadius: BorderRadius.circular(32),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, color: i == _tab ? accent : Colors.black87),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      t(label),
                                      maxLines: 1,
                                      style: TextStyle(color: i == _tab ? accent : Colors.black87, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
  );
}
