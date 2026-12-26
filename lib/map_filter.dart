import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'station_icon.dart';
import 'widgets.dart';

/// Shows or hides the buses and the bikes on the map.
class MapFilter extends StatelessWidget {
  final bool buses, bikes;

  /// Whether there are bike stations in view; without them their chip is hidden.
  final bool hasBikes;
  final ValueChanged<bool> onBuses, onBikes;
  const MapFilter({
    super.key,
    required this.buses,
    required this.bikes,
    required this.hasBikes,
    required this.onBuses,
    required this.onBikes,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      _chip(context, Icons.directions_bus, t('Buses'), accent, buses, onBuses),
      if (hasBikes) _chip(context, Icons.directions_bike, t('Bikes'), mechanicalBikeColor, bikes, onBikes),
    ],
  );

  Widget _chip(
    BuildContext context,
    IconData icon,
    String label,
    Color color,
    bool selected,
    ValueChanged<bool> onSelected,
  ) {
    return FilterChip(
      label: Icon(icon, size: 22, color: selected ? Colors.white : color, semanticLabel: label),
      tooltip: label,
      selected: selected,
      showCheckmark: false,
      elevation: 2,
      backgroundColor: Theme.of(context).colorScheme.surface,
      selectedColor: color,
      side: BorderSide(color: color, width: 1.5),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: onSelected,
    );
  }
}
