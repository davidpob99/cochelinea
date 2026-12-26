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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final l in lines.values)
                          GestureDetector(
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(l))),
                            child: LineBadge(l.code, l.color, textColor: l.textColor, size: 40),
                          ),
                      ],
                    ),
                  ),
                  SectionHeader(t('Next departures')),
                  DepartureList(next, lines),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
