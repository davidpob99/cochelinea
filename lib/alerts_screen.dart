import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'favorites.dart';
import 'line_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Service changes: suspended lines, detours, closed stops.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  String? _province; // null = favorites
  late var _alerts = Api.alerts();

  void _select(String? id) => setState(() {
    _province = id;
    _alerts = Api.alerts(provinceId: id);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppHeader(
      action: IconButton(icon: const Icon(Icons.refresh), onPressed: () => _select(_province)),
    ),
    body: ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) => FutureBuilder(
        future: _alerts,
        builder: (context, snap) {
          final fav = _province == null;
          final loading = snap.connectionState != ConnectionState.done;
          final alerts = [
            for (final a in snap.data ?? const <LineAlert>[])
              if (!fav || a.lines.any((l) => Favorites.instance.hasLine(l.id))) a,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 120),
            children: [
              ProvinceCircles(_province, _select),
              SectionHeader(fav ? t('My alerts') : t('Alerts')),
              if (loading || snap.hasError)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: loading ? const CircularProgressIndicator() : Text(t('Could not load alerts'))),
                )
              else if (alerts.isEmpty)
                _empty(
                  context,
                  fav ? t('No service changes on your favorite lines.') : t('No service changes in this province.'),
                )
              else
                for (final a in alerts) _AlertTile(a),
            ],
          );
        },
      ),
    ),
  );

  Widget _empty(BuildContext context, String text) => Container(
    color: context.colors.surface,
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
    child: Column(
      children: [
        Container(
          width: 160,
          height: 160,
          decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor, shape: BoxShape.circle),
          child: const Icon(Icons.notifications_active, size: 88, color: Color(0xFFF3C64F)),
        ),
        const SizedBox(height: 32),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20)),
      ],
    ),
  );
}

class _AlertTile extends StatelessWidget {
  final LineAlert item;
  const _AlertTile(this.item);

  void _open(BuildContext context, Line line) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(line)));

  @override
  Widget build(BuildContext context) {
    final (:alert, :lines) = item;
    final description = alert.description;
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Material(
        color: context.colors.surface,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: lines.isEmpty
              ? SizedBox(width: 52, child: Icon(Icons.campaign_outlined, size: 32, color: context.colors.primary))
              : LineBadge(lines.first.code, lines.first.color, textColor: lines.first.textColor, size: 52),
          title: Text(alert.title, style: const TextStyle(fontSize: 17)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (alert.suspended) const SuspendedLabel(),
              if (description != null && description.isNotEmpty) Text(description),
              if (lines.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final l in lines.skip(1))
                        GestureDetector(
                          onTap: () => _open(context, l),
                          child: LineBadge(l.code, l.color, textColor: l.textColor, size: 32),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          onTap: lines.isEmpty ? null : () => _open(context, lines.first),
        ),
      ),
    );
  }
}
