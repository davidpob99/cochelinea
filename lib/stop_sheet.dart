import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'departures.dart';
import 'i18n.dart';
import 'line_screen.dart';
import 'planner/place_picker.dart';
import 'planner/planner_screen.dart';
import 'widgets.dart';

/// Stop name, its lines (tap opens the line) and next departures.
void showStopSheet(BuildContext context, Stop stop) {
  final data = loadStop(stop.id);
  final later = data.then((d) => Api.laterDepartures(stop.id, {for (final n in d.$1) ?n.lineId}))..ignore();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      maxChildSize: 0.9,
      builder: (_, scroll) => ListView(
        controller: scroll,
        children: [
          ListTile(
            title: Text(stop.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            subtitle: StopSubtitle(stop.id, stop.code),
            trailing: FavoriteStar(stop.id, stop.name, stop.code),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => PlannerScreen(to: PlannerPlace.of(stop))),
                ),
                icon: const Icon(Icons.directions),
                label: Text(t('Directions')),
              ),
            ),
          ),
          FutureBuilder(
            future: data,
            builder: (_, snap) {
              if (!snap.hasData) {
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: snap.hasError ? Text(t('Could not load stop')) : const CircularProgressIndicator(),
                  ),
                );
              }
              final (next, lines) = snap.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: LineBadges(lines.values)),
                  SectionHeader(t('Next departures')),
                  DepartureList(next, lines),
                  LaterDepartures(later, lines),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

/// One badge per line. Those that look the same, as all of Renfe's regional lines do, share
/// one that lets choose by name.
class LineBadges extends StatelessWidget {
  final Iterable<Line> lines;
  const LineBadges(this.lines, {super.key});

  void _open(BuildContext context, Line line) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LineScreen(line)));

  void _choose(BuildContext context, List<Line> same) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      maxChildSize: 0.9,
      builder: (_, scroll) => ListView(
        controller: scroll,
        children: [
          for (final l in same)
            ListTile(
              leading: LineBadge(l.code, l.color, textColor: l.textColor, size: 40),
              title: Text(l.name),
              onTap: () {
                Navigator.pop(sheet);
                _open(context, l);
              },
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final groups = <(String, Color), List<Line>>{};
    for (final l in lines) {
      groups.putIfAbsent((l.code, l.color), () => []).add(l);
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final same in groups.values)
          GestureDetector(
            onTap: () => same.length == 1
                ? _open(context, same.single)
                : _choose(context, same..sort((a, b) => a.name.compareTo(b.name))),
            child: LineBadge(same.first.code, same.first.color, textColor: same.first.textColor, size: 40),
          ),
      ],
    );
  }
}
