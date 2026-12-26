import 'dart:ui';

import '../catalog.dart';
import '../models.dart';
import 'burgos_source.dart';
import 'buscyl_source.dart';
import 'gtfs_source.dart';

/// A provider of places to show on the map.
abstract interface class DataSource {
  /// Prefix of its ids ("id:..."). Buscyl's ids have none.
  String get id;
  String get name;
  TransportMode get mode;

  /// Color of its places on the map.
  Color get color;

  Future<List<Place>> placesInBox(double minLon, double minLat, double maxLon, double maxLat);
}

/// Scheduled transport: lines, stops and timetables.
abstract interface class TransitSource implements DataSource {
  Future<Catalog> catalog();

  /// [lon, lat] pairs, or null if no shape.
  Future<List<List<double>>?> routeShape(String routeId);

  /// Next departures at a stop, live ones included.
  Future<List<Departure>> departures(String stopId);

  Future<DayTrips> trips(String routeId, DateTime day);

  /// Passing time at each stop of [trip], in order.
  Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day);

  Future<List<Alert>> alerts();
}

class Sources {
  static final buscyl = BuscylSource();

  /// Replaceable in tests.
  static List<DataSource> all = [buscyl, GtfsSource(auvasa), BurgosSource()];

  static Iterable<TransitSource> get transit => all.whereType<TransitSource>();

  /// Source owning a line, route or stop [id]; ids without a known prefix are Buscyl's.
  static TransitSource of(String id) {
    final colon = id.indexOf(':');
    final prefix = colon < 0 ? null : id.substring(0, colon);
    return transit.firstWhere((s) => s.id == prefix, orElse: () => buscyl);
  }
}

/// Memoizes [fetch] under [key]; a failed fetch is forgotten so the next call retries.
Future<T> memoize<T>(Map<String, Future<T>> cache, String key, Future<T> Function() fetch) => cache.putIfAbsent(
  key,
  () => fetch().catchError((Object e) {
    cache.remove(key);
    throw e;
  }),
);
