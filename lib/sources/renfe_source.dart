import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';

/// Renfe's trains. Its alerts cover every Cercanías network in Spain.
class RenfeSource extends GtfsSource {
  RenfeSource() : super(renfe);

  @override
  Future<List<Alert>> alerts() async {
    final (c, all) = await (catalog(), super.alerts()).wait;
    return regional(c, all);
  }

  /// The [alerts] about lines of the catalog or stations of the region.
  static List<Alert> regional(Catalog c, List<Alert> alerts) => [
    for (final a in alerts)
      if ((
            {
              for (final id in a.lineIds)
                if (c.lineById.containsKey(_line(id))) _line(id),
            },
            {
              for (final id in a.stopIds)
                if (c.stopById[id]?['province_id'] != null) id,
            },
          )
          case (final lines, final stops) when lines.isNotEmpty || stops.isNotEmpty)
        Alert(title: a.title, description: a.description, lineIds: lines, stopIds: stops, suspended: a.suspended),
  ];

  /// Each direction is a route there: "47T0001C1" and "47T0002C1" are line "47C1".
  /// Same rule as in tool/build_renfe.dart.
  static String _line(String id) => id.replaceFirst(RegExp(r'T\d{4}'), '');
}
