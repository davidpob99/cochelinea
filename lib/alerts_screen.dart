import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'favorites.dart';
import 'line_screen.dart';
import 'widgets.dart';

/// Only source for now: lines whose name ends in "(SUSP)".
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  String? _province; // null = favorites
  late var _lines = Api.lines(q: '(SUSP)');

  void _select(String? id) => setState(() {
    _province = id;
    _lines = Api.lines(q: '(SUSP)', provinceId: id);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const AppHeader(),
    body: ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) => FutureBuilder(
        future: _lines,
        builder: (context, snap) {
          final fav = _province == null;
          final lines = [
            for (final l in snap.data ?? <Line>[])
              if (!fav || Favorites.instance.hasLine(l.id)) l,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 120),
            children: [
              ProvinceCircles(_province, _select),
              SectionHeader(fav ? t('My alerts') : t('Alerts')),
              if (!snap.hasData)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: snap.hasError ? Text(t('Could not load alerts')) : const CircularProgressIndicator(),
                  ),
                )
              else if (lines.isEmpty)
                _empty(
                  fav ? t('No service changes on your favorite lines.') : t('No service changes in this province.'),
                )
              else
                for (final l in lines)
                  Container(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 1),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      leading: LineBadge(l.code, l.color, size: 52),
                      title: Text(l.name.replaceAll('(SUSP)', '').trim(), style: const TextStyle(fontSize: 17)),
                      subtitle: const SuspendedLabel(),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(l))),
                    ),
                  ),
            ],
          );
        },
      ),
    ),
  );

  Widget _empty(String text) => Container(
    color: Colors.white,
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
    child: Column(
      children: [
        Container(
          width: 160,
          height: 160,
          decoration: const BoxDecoration(color: bg, shape: BoxShape.circle),
          child: const Icon(Icons.notifications_active, size: 88, color: Color(0xFFF3C64F)),
        ),
        const SizedBox(height: 32),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20)),
      ],
    ),
  );
}
