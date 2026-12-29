import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'station_icon.dart';
import 'widgets.dart';

/// Station name, its bikes and its free docks.
void showStationSheet(BuildContext context, BikeStation station) {
  final status = Api.station(station.id);
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(station.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            subtitle: StopSubtitle(station.id, station.code),
            trailing: FavoriteStar(station.id, station.name, station.code),
          ),
          StationStatus(status, initial: station),
        ],
      ),
    ),
  );
}

/// Bikes of each kind and free docks, with a notice when the station is not working.
class StationStatus extends StatelessWidget {
  final Future<BikeStation> station;
  final BikeStation? initial;
  const StationStatus(this.station, {super.key, this.initial});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: station,
    initialData: initial,
    builder: (context, snap) {
      final s = snap.data;
      if (snap.hasError || s == null) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Center(child: snap.hasError ? Text(t('Could not load station')) : const CircularProgressIndicator()),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _count(Icons.directions_bike, mechanicalBikeColor, s.mechanical, t('Mechanical bikes')),
                _count(Icons.electric_bike, electricBikeColor, s.electric, t('Electric bikes')),
                _count(Icons.local_parking, Colors.grey, s.docks, t('Free docks')),
              ],
            ),
            for (final notice in [
              if (!s.renting) t('Bikes cannot be taken from this station now.'),
              if (!s.returning) t('Bikes cannot be returned to this station now.'),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(notice, textAlign: TextAlign.center),
              ),
          ],
        ),
      );
    },
  );

  Widget _count(IconData icon, Color color, int count, String label) => Expanded(
    child: MergeSemantics(
      child: Column(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 4),
          Text('$count', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          Text(label, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
