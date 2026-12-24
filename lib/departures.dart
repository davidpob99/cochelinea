import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'line_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Departures grouped by line + headsign
class DepartureList extends StatelessWidget {
  final List<Departure> departures;
  final Map<String, Line> lines;
  const DepartureList(this.departures, this.lines, {super.key});

  @override
  Widget build(BuildContext context) {
    if (departures.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(t('No upcoming departures')),
      );
    }
    final groups = <String, List<Departure>>{};
    for (final d in departures) {
      groups.putIfAbsent('${d.lineCode}|${d.headsign}', () => []).add(d);
    }
    final grey = TextStyle(color: context.colors.onSurfaceVariant, fontSize: 15);
    return Column(
      children: [
        for (final g in groups.values)
          InkWell(
            onTap: switch (lines[g.first.lineId]) {
              final line? => () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => LineScreen(line)),
              ),
              null => null,
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  LineBadge(
                    g.first.lineCode ?? '?',
                    lines[g.first.lineId]?.color ?? hexColor(null),
                    textColor: lines[g.first.lineId]?.textColor ?? Colors.white,
                    size: 52,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.take(2).map((d) => d.label).join(' | '),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              g.first.live ? Icons.sensors : Icons.schedule,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(g.first.live ? t('Live') : t('Scheduled')),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.arrow_forward,
                              size: 18,
                              color: context.colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${t('To')} ${g.first.headsign ?? ''}',
                                style: grey,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Next departures plus the stop's lines by id.
Future<(List<Departure>, Map<String, Line>)> loadStop(String stopId) async {
  final r = await (Api.next(stopId), Api.lines(stopId: stopId)).wait;
  return (r.$1, {for (final l in r.$2) l.id: l});
}
