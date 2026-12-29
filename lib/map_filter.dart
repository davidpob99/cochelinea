import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'sources/gtfs_source.dart';
import 'station_icon.dart';
import 'widgets.dart';

/// Shows or hides the buses, the trains and the bikes on the map.
class MapFilter extends StatelessWidget {
  final bool buses, trains, bikes;

  /// Whether there are train and bike stations in view; without them their button is hidden.
  final bool hasTrains, hasBikes;
  final ValueChanged<bool> onBuses, onTrains, onBikes;
  const MapFilter({
    super.key,
    required this.buses,
    required this.trains,
    required this.bikes,
    required this.hasTrains,
    required this.hasBikes,
    required this.onBuses,
    required this.onTrains,
    required this.onBikes,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      _circle(context, Icons.directions_bus, t('Buses'), accent, buses, onBuses),
      if (hasTrains) _circle(context, Icons.train, t('Trains'), renfe.color, trains, onTrains),
      if (hasBikes) _circle(context, Icons.directions_bike, t('Bikes'), mechanicalBikeColor, bikes, onBikes),
    ],
  );

  Widget _circle(
    BuildContext context,
    IconData icon,
    String label,
    Color color,
    bool selected,
    ValueChanged<bool> onSelected,
  ) {
    return Semantics(
      toggled: selected,
      child: IconButton(
        icon: Icon(icon, size: 24),
        tooltip: label,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(48),
          shape: const CircleBorder(),
          elevation: 2,
          shadowColor: Colors.black,
          foregroundColor: selected ? Colors.white : color,
          backgroundColor: selected ? color : Theme.of(context).colorScheme.surface,
          side: BorderSide(color: color, width: 1.5),
        ),
        onPressed: () => onSelected(!selected),
      ),
    );
  }
}
