import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'line_screen.dart';
import 'widgets.dart';

/// Departures grouped by line + headsign. Different lines can have the same code, as all of
/// Renfe's regional ones do.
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
      groups.putIfAbsent('${d.lineId}|${d.lineCode}|${d.headsign}', () => []).add(d);
    }
    return Column(
      children: [
        for (final g in groups.values)
          _DepartureRow(
            g.first,
            lines[g.first.lineId],
            when: g.take(2).map((d) => d.label).join(' | '),
            label: t(g.first.live ? 'Live' : 'Scheduled'),
          ),
      ],
    );
  }
}

/// Lines of a stop without more departures today, with the day and time of the next one.
class LaterDepartures extends StatelessWidget {
  final Future<List<LaterDeparture>> departures;
  final Map<String, Line> lines;
  const LaterDepartures(this.departures, this.lines, {super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: departures,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final found = snap.data ?? const [];
      if (found.isEmpty) return const SizedBox();
      final format = MaterialLocalizations.of(context).formatMediumDate;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(t('No more departures today')),
          for (final (:departure, :skipped) in found)
            _DepartureRow(
              departure,
              lines[departure.lineId],
              when: '${format(departure.time.toLocal())}, ${hhmm(departure.time)}',
              label: t(skipped ? 'Next published departure' : 'Next departure'),
            ),
        ],
      );
    },
  );
}

class _DepartureRow extends StatelessWidget {
  final Departure departure;
  final Line? line;
  final String when, label;
  const _DepartureRow(this.departure, this.line, {required this.when, required this.label});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: switch (line) {
      final line? => () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => LineScreen(line, routeId: departure.routeId)),
      ),
      null => null,
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(
        children: [
          LineBadge(
            departure.lineCode ?? '?',
            line?.color ?? hexColor(null),
            textColor: line?.textColor ?? Colors.white,
            size: 52,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(departure.live ? Icons.sensors : Icons.schedule, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(label)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.arrow_forward, size: 18, color: Colors.black54),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${t('To')} ${departure.headsign ?? ''}',
                        style: const TextStyle(color: Colors.black54, fontSize: 15),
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
  );
}

/// Next departures plus the stop's lines by id.
Future<(List<Departure>, Map<String, Line>)> loadStop(String stopId) async {
  final r = await (Api.next(stopId), Api.lines(stopId: stopId)).wait;
  return (r.$1, {for (final l in r.$2) l.id: l});
}
