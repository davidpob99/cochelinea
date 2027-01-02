import 'dart:ui';

import '../catalog.dart';
import '../models.dart';
import 'biki_source.dart';
import 'burgos_source.dart';
import 'buscyl_source.dart';
import 'gtfs_schedule.dart';
import 'gtfs_source.dart';
import 'renfe_source.dart';
import 'salamanca_source.dart';
import 'siri_source.dart';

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

  /// The whole timetable, to plan journeys with.
  Future<GtfsSchedule> timetable();

  /// [lon, lat] pairs, or null if no shape.
  Future<List<List<double>>?> routeShape(String routeId);

  /// Next departures at a stop, live ones included.
  Future<List<Departure>> departures(String stopId);

  /// For each line of a stop without more departures today, its next one, by time. Leaves out
  /// the lines in [shown], and those without any.
  Future<List<LaterDeparture>> laterDepartures(String stopId, Set<String> shown);

  Future<DayTrips> trips(String routeId, DateTime day);

  /// The first day any of the routes runs after [after] and up to [last]; null if none of them
  /// has a timetable.
  Future<NextService?> nextService(List<String> routeIds, DateTime after, DateTime last);

  /// Passing time at each stop of [trip], in order.
  Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day);

  Future<List<Alert>> alerts();
}

/// Stations of shared vehicles: no lines or timetables.
abstract interface class StationSource implements DataSource {
  /// All of them, with their current vehicles and docks.
  Future<List<BikeStation>> stations();

  Future<List<BikeStation>> searchStations(String q);
}

class Sources {
  static final buscyl = BuscylSource();

  /// Replaceable in tests.
  static List<DataSource> all = [
    buscyl,
    GtfsSource(auvasa),
    BurgosSource(),
    GtfsSource(aranda),
    SalamancaSource(),
    GtfsSource(leon),
    SiriSource(palencia),
    SiriSource(avila),
    SiriSource(soria),
    SiriSource(segovia),
    RenfeSource(),
    BikiSource(),
  ];

  static Iterable<TransitSource> get transit => all.whereType<TransitSource>();

  /// Source owning any [id]; ids without a known prefix are Buscyl's.
  static DataSource owner(String id) {
    final colon = id.indexOf(':');
    final prefix = colon < 0 ? null : id.substring(0, colon);
    return all.firstWhere((s) => s.id == prefix, orElse: () => buscyl);
  }

  /// Source owning a line, route or stop [id].
  static TransitSource of(String id) => switch (owner(id)) {
    final TransitSource s => s,
    _ => buscyl,
  };
}

/// Memoizes [fetch] under [key]; a failed fetch is forgotten so the next call retries.
Future<T> memoize<T>(Map<String, Future<T>> cache, String key, Future<T> Function() fetch) => cache.putIfAbsent(
  key,
  () => fetch().catchError((Object e) {
    cache.remove(key);
    throw e;
  }),
);
